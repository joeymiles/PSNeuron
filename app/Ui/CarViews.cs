// The pictures of the car vision course: the road from above, the forward camera, and the scores.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Linq;
using System.Windows.Forms;

namespace PSNeuron.Ui
{
    /// <summary>The parts of the system so far, in the order a picture passes through them.</summary>
    public sealed class PipelineView : Canvas
    {
        string[] parts = new string[0];
        /// <summary>Parts that start with + are new in this stage.</summary>
        public void SetParts(string[] list) { parts = list; AccessibleName = "The system so far: " + string.Join(", then ", list.Select(p => p.TrimStart('+'))); Invalidate(); }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Back);
            if (parts.Length == 0) return;
            Theme.Write(g, "The system so far", Theme.Small, Theme.Muted, new RectangleF(Px(18), 0, Px(130), Height), StringAlignment.Near, StringAlignment.Center);
            float x = Px(146), gap = Px(26), room = (Width - x - Px(16) - gap * (parts.Length - 1)) / parts.Length, wide = Math.Min(room, Px(172)), high = Px(30), y = (Height - high) / 2f;
            for (int i = 0; i < parts.Length; i++, x += wide + gap)
            {
                bool isNew = parts[i].StartsWith("+");
                var r = new RectangleF(x, y, wide, high);
                using (var path = Theme.Round(r, Px(6)))
                using (var b = new SolidBrush(isNew ? Theme.Mix(Theme.Back, Theme.Amber, 0.16) : Theme.Surface3))
                using (var p = new Pen(isNew ? Theme.Amber : Theme.LineStrong, Px(1.2))) { g.FillPath(b, path); g.DrawPath(p, path); }
                Theme.Write(g, parts[i].TrimStart('+'), Theme.Small, isNew ? Theme.Amber : Theme.Text, r, StringAlignment.Center, StringAlignment.Center);
                if (i + 1 == parts.Length) break;
                using (var p = new Pen(Theme.Muted, Px(1.5)))
                {
                    float a = r.Right + Px(5), e = r.Right + gap - Px(5), m = y + high / 2;
                    g.DrawLine(p, a, m, e, m);
                    g.DrawLines(p, new[] { new PointF(e - Px(4), m - Px(4)), new PointF(e, m), new PointF(e - Px(4), m + Px(4)) });
                }
            }
        }
    }

    /// <summary>The flat world from above, with our car in the middle, and what the eight cameras see below it.</summary>
    public sealed class RoadView : Canvas
    {
        const double Reach = 16;
        const int Cells = 10, Pixels = 64;
        public string Title { get; set; } = "";
        public string Legend { get; set; } = "";
        /// <summary>Real vehicles as x, y, half width, half height, truck (0 or 1).</summary>
        public float[][] Vehicles { get; set; } = new float[0][];
        public bool OutlineOnly { get; set; }
        /// <summary>What separate cameras reported, in the same form as Vehicles.</summary>
        public float[][] Reports { get; set; } = new float[0][];
        /// <summary>How sure the network is of each square, row by row from the far left.</summary>
        public float[] Squares { get; set; }
        /// <summary>The camera pixels to show below the map.</summary>
        public float[] Row { get; set; }
        /// <summary>How much the chosen square looks at each pixel.</summary>
        public float[] Look { get; set; }
        public int Chosen { get; set; } = -1;
        /// <summary>How sure the network is of each spot along the road ahead, and how far ahead that road is.</summary>
        public float[] Spots { get; set; }
        public double SpotsAt { get; set; } = 12;
        public bool CanChoose { get; set; }
        public event Action<int> SquareClicked;

        /// <summary>Takes everything off the map.</summary>
        public void Wipe()
        {
            Vehicles = new float[0][]; Reports = new float[0][]; Squares = Row = Look = Spots = null;
            Chosen = -1; CanChoose = OutlineOnly = false; Title = Legend = ""; Cursor = Cursors.Default;
        }

        float StripHeight { get { return Px(66); } }
        float LegendHeight { get { return Px(40); } }

        RectangleF Area
        {
            get
            {
                float side = Math.Max(1, Math.Min(Width - Px(24), Height - Px(36) - StripHeight - LegendHeight));
                return new RectangleF((Width - side) / 2, Px(34), side, side);
            }
        }

        static float Sx(RectangleF r, double x) { return r.X + (float)((x + Reach) / (2 * Reach)) * r.Width; }
        static float Sy(RectangleF r, double y) { return r.Y + (float)((Reach - y) / (2 * Reach)) * r.Height; }
        static RectangleF Box(RectangleF r, float[] v) { return RectangleF.FromLTRB(Sx(r, v[0] - v[2]), Sy(r, v[1] + v[3]), Sx(r, v[0] + v[2]), Sy(r, v[1] - v[3])); }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            RectangleF r = Area;
            if (CanChoose && SquareClicked != null && r.Contains(e.Location))
                SquareClicked(Math.Min(Cells - 1, (int)((e.Y - r.Y) / r.Height * Cells)) * Cells + Math.Min(Cells - 1, (int)((e.X - r.X) / r.Width * Cells)));
            base.OnMouseDown(e);
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            Theme.Heading(g, Title, Px(12), Px(11));
            RectangleF r = Area;
            using (var b = new SolidBrush(Theme.Back)) g.FillRectangle(b, r);
            Region before = g.Clip;
            g.SetClip(r);
            float cell = r.Width / Cells;
            if (Squares != null)
                for (int i = 0; i < Squares.Length; i++)
                    if (Squares[i] > 0.03f)
                        using (var b = new SolidBrush(Theme.Mix(Theme.Back, Theme.Red, Math.Min(1, Squares[i]))))
                            g.FillRectangle(b, r.X + i % Cells * cell, r.Y + i / Cells * cell, cell, cell);
            if (Spots != null)
                for (int i = 0; i < Spots.Length; i++)
                {
                    // One spot can never be certain for long, so the strongest one sets the brightness.
                    double x = i * 2 - Spots.Length + 1, sure = Math.Min(1, Spots[i] * 1.8);
                    if (sure > 0.05) using (var b = new SolidBrush(Theme.Mix(Theme.Back, Theme.Red, sure))) g.FillRectangle(b, RectangleF.FromLTRB(Sx(r, x - 1), Sy(r, SpotsAt + 1.5), Sx(r, x + 1), Sy(r, SpotsAt - 1.5)));
                }
            using (var p = new Pen(Theme.Line)) for (int i = 0; i <= Cells; i++) { g.DrawLine(p, r.X + i * cell, r.Y, r.X + i * cell, r.Bottom); g.DrawLine(p, r.X, r.Y + i * cell, r.Right, r.Y + i * cell); }
            float cx = Sx(r, 0), cy = Sy(r, 0);
            if (Look != null)
            {
                float most = Math.Max(1e-6f, Look.Max()), reach = r.Width * 0.72f;
                for (int i = 0; i < Pixels; i++)
                {
                    double t = Look[i] / most;
                    if (t < 0.06) continue;
                    // GDI measures clockwise from the right, the cameras clockwise from straight ahead.
                    float start = (i - 4f) / Pixels * 360 - 90;
                    using (var b = new SolidBrush(Color.FromArgb((int)(20 + 120 * t), Theme.Blue))) g.FillPie(b, cx - reach, cy - reach, 2 * reach, 2 * reach, start, 360f / Pixels);
                }
            }
            foreach (float[] v in Vehicles) DrawVehicle(g, Box(r, v), v[4] > 0.5f, OutlineOnly);
            foreach (float[] v in Reports) using (var p = new Pen(Theme.Amber, Px(2.2)) { DashStyle = DashStyle.Dash }) { RectangleF b = Box(r, v); g.DrawRectangle(p, b.X, b.Y, b.Width, b.Height); }
            if (Chosen >= 0) using (var p = new Pen(Theme.Blue, Px(2.5))) g.DrawRectangle(p, r.X + Chosen % Cells * cell, r.Y + Chosen / Cells * cell, cell, cell);
            var own = new RectangleF(Sx(r, -1), Sy(r, 2.3), Sx(r, 1) - Sx(r, -1), Sy(r, -2.3) - Sy(r, 2.3));
            using (var path = Theme.Round(own, Px(4))) using (var b = new SolidBrush(Theme.Text)) g.FillPath(b, path);
            using (var b = new SolidBrush(Theme.Back)) g.FillRectangle(b, own.X + own.Width * 0.18f, own.Y + own.Height * 0.24f, own.Width * 0.64f, own.Height * 0.16f);
            g.Clip = before;
            float y = r.Bottom + Px(8);
            if (Row != null) DrawStrip(g, new RectangleF(r.X, y, r.Width, Px(24)));
            Theme.Write(g, Legend, Theme.Small, Theme.Text2, new RectangleF(Px(12), Height - LegendHeight - Px(4), Width - Px(24), LegendHeight + Px(2)), StringAlignment.Near, StringAlignment.Near);
        }

        static void DrawVehicle(Graphics g, RectangleF b, bool truck, bool outline)
        {
            using (var path = Theme.Round(b, Px(3)))
            {
                if (!outline) using (var f = new SolidBrush(truck ? Theme.LineStrong : Theme.Muted)) g.FillPath(f, path);
                using (var p = new Pen(Theme.Text2, Px(1.4))) g.DrawPath(p, path);
            }
        }

        void DrawStrip(Graphics g, RectangleF r)
        {
            // Straight ahead is in the middle, and both ends look backwards.
            float w = r.Width / Pixels, most = Look == null ? 1 : Math.Max(1e-6f, Look.Max());
            for (int i = 0; i < Pixels; i++)
            {
                int p = (i + 36) % Pixels;
                using (var b = new SolidBrush(Theme.Mix(Theme.Back, Theme.Text, Math.Clamp(Row[p], 0, 1)))) g.FillRectangle(b, r.X + i * w, r.Y, w + 0.6f, r.Height);
                if (Look != null && Look[p] / most > 0.06f) using (var b = new SolidBrush(Color.FromArgb((int)(255 * Math.Min(1, 0.25 + Look[p] / most)), Theme.Blue))) g.FillRectangle(b, r.X + i * w, r.Bottom + Px(1), w + 0.6f, Px(4));
            }
            using (var p = new Pen(Theme.LineStrong)) { g.DrawRectangle(p, r.X, r.Y, r.Width, r.Height); for (int c = 0; c < 8; c++) { float x = r.X + (c * 8 + 4) * w; g.DrawLine(p, x, r.Y, x, r.Bottom); } }
            string[] names = { "back", "left", "front", "right", "back" };
            for (int i = 0; i < names.Length; i++)
                Theme.Write(g, names[i], Theme.Small, Theme.Muted, new RectangleF(r.X + r.Width * i / 4 - (i == 0 ? 0 : i == 4 ? Px(60) : Px(30)), r.Bottom + Px(6), Px(60), Px(18)), i == 0 ? StringAlignment.Near : i == 4 ? StringAlignment.Far : StringAlignment.Center, StringAlignment.Near);
        }
    }

    /// <summary>One small picture from the forward camera, and what the network says about it.</summary>
    public sealed class FrontView : Canvas
    {
        public int Wide { get; set; }
        public int High { get; set; }
        public float[] Picture { get; set; }
        /// <summary>One line per question: the question, the network's answer, the truth, and whether it is right.</summary>
        public string[][] Lines { get; set; } = new string[0][];

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            Theme.Heading(g, "What the forward camera sees", Px(12), Px(11));
            if (Picture == null) return;
            float size = Math.Min((Width - Px(24)) / (float)Wide, (Height - Px(150)) / (float)High), left = (Width - size * Wide) / 2, top = Px(34);
            for (int i = 0; i < Picture.Length; i++)
                using (var b = new SolidBrush(Theme.Mix(Color.Black, Theme.Text, Math.Clamp(Picture[i], 0, 1)))) g.FillRectangle(b, left + i % Wide * size, top + i / Wide * size, size + 0.6f, size + 0.6f);
            float y = top + High * size + Px(10);
            float[] at = { 0, 0.4f, 0.73f };
            string[] heads = { "Question", "Network says", "Truth" };
            float room = Width - Px(24);
            for (int c = 0; c < 3; c++) Theme.Write(g, heads[c], Theme.Small, Theme.Muted, new RectangleF(Px(12) + room * at[c], y, room * 0.4f, Px(18)), StringAlignment.Near, StringAlignment.Near);
            foreach (string[] line in Lines)
            {
                y += Px(24);
                for (int c = 0; c < 3; c++)
                {
                    Color color = c == 0 ? Theme.Text : c == 2 || line[3] == "" ? Theme.Text2 : line[3] == "yes" ? Theme.Green : Theme.RedText;
                    Theme.Write(g, line[c], c == 0 ? Theme.Bold : Theme.Body, color, new RectangleF(Px(12) + room * at[c], y, room * 0.4f, Px(22)), StringAlignment.Near, StringAlignment.Near);
                }
            }
        }
    }

    /// <summary>A few numbers as bars, with a sentence under them.</summary>
    public sealed class BarsView : Canvas
    {
        public string Title { get; set; } = "";
        public string Note { get; set; } = "";
        string[] labels = new string[0], values = new string[0];
        double[] shares = new double[0];
        int[] colors = new int[0];
        static readonly Color[] Palette = { Theme.Muted, Theme.Amber, Theme.Green };

        /// <summary>A share runs from 0 to 1. A negative one means there is no number yet. Colors: 0 plain, 1 before, 2 after.</summary>
        public void SetBars(string[] names, double[] parts, string[] texts, int[] kinds) { labels = names; shares = parts; values = texts; colors = kinds; Invalidate(); }

        float Bottom { get { return Px(40) + labels.Length * Px(48); } }
        /// <summary>How tall the content is, so the tests can check that it fits.</summary>
        public float ContentHeight(Graphics g) { return Paragraphs(g, false); }

        float Paragraphs(Graphics g, bool draw)
        {
            float y = Bottom + Px(8), w = Width - Px(28);
            foreach (string part in Note.Split(new[] { "\n\n" }, StringSplitOptions.RemoveEmptyEntries))
            {
                float height = g.MeasureString(part, Theme.Body, (int)w).Height;
                if (draw) Theme.Write(g, part, Theme.Body, Theme.Text2, new RectangleF(Px(14), y, w, height + 1), StringAlignment.Near, StringAlignment.Near);
                y += height + Px(9);
            }
            return y;
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            Theme.Heading(g, Title, Px(14), Px(11));
            float w = Width - Px(28), y = Px(40);
            for (int i = 0; i < labels.Length; i++, y += Px(48))
            {
                Color c = Palette[colors[i]];
                Theme.Write(g, labels[i], Theme.Body, Theme.Text, new RectangleF(Px(14), y, w, Px(20)), StringAlignment.Near, StringAlignment.Near);
                Theme.Write(g, shares[i] < 0 ? "not trained yet" : values[i], Theme.Bold, shares[i] < 0 ? Theme.Muted : Theme.Text, new RectangleF(Px(14), y, w, Px(20)), StringAlignment.Far, StringAlignment.Near);
                using (var b = new SolidBrush(Theme.Back)) g.FillRectangle(b, Px(14), y + Px(23), w, Px(9));
                if (shares[i] > 0) using (var b = new SolidBrush(c)) g.FillRectangle(b, Px(14), y + Px(23), (float)(w * Math.Min(1, shares[i])), Px(9));
            }
            Paragraphs(g, true);
        }
    }
}
