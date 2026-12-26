// The score card, which shows what gets mixed up with what, and the cards that compare a network with simpler methods.
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace PSNeuron.Ui
{
    /// <summary>A confusion matrix on the left, and precision, recall and F1 on the right.</summary>
    public sealed class ScoreView : Canvas
    {
        public sealed class Row { public string Name, Rows, Precision, Recall, F1; public bool Weakest; }

        Row[] rows = new Row[0];
        int[][] counts;
        /// <summary>Shown instead of the matrix when there are too many answers for one.</summary>
        public string Instead { get; set; }

        /// <summary>counts[answer][said], or null to leave the matrix out.</summary>
        public void SetCard(int[][] matrix, Row[] table) { counts = matrix; rows = table; Invalidate(); }

        // The names go above the columns if they fit there. If not, the columns get the numbers of the rows.
        bool NamesFit(Graphics g, float cell) { return rows.All(r => g.MeasureString(r.Name, Theme.Small).Width < cell); }

        float NameWidth(Graphics g, bool numbered)
        {
            float widest = 0;
            for (int i = 0; i < rows.Length; i++) widest = Math.Max(widest, g.MeasureString(Label(i, numbered), Theme.Small).Width);
            return Math.Min(Px(190), widest + Px(8));
        }

        string Label(int i, bool numbered) { return numbered ? (i + 1) + "  " + rows[i].Name : rows[i].Name; }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            if (rows.Length == 0) return;
            if (counts == null) { DrawTable(g, Px(16), Width - Px(32), false); return; }
            float half = Width * 0.5f;
            DrawMatrix(g, new RectangleF(Px(16), 0, half - Px(32), Height));
            DrawTable(g, half + Px(8), half - Px(24), !NamesFit(g, CellOf(g, half - Px(32))));
        }

        float CellOf(Graphics g, float width)
        {
            float names = NameWidth(g, true) + Px(18);
            return Math.Min(Math.Min(Px(110), (width - names) / rows.Length), (Height - Px(74)) / rows.Length);
        }

        void DrawMatrix(Graphics g, RectangleF r)
        {
            Theme.Heading(g, "What it said, for each right answer", r.X, Px(8));
            float cell = CellOf(g, r.Width);
            bool numbered = !NamesFit(g, cell);
            float left = r.X + NameWidth(g, true) + Px(18), top = Px(66);
            Theme.Write(g, "it said", Theme.Small, Theme.Muted, new RectangleF(left, Px(28), cell * rows.Length, Px(18)), StringAlignment.Center, StringAlignment.Near);
            using (var turned = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
            {
                var state = g.Save();
                g.TranslateTransform(r.X + Px(7), top + cell * rows.Length / 2);
                g.RotateTransform(-90);
                using (var b = new SolidBrush(Theme.Muted)) g.DrawString("really", Theme.Small, b, 0, 0, turned);
                g.Restore(state);
            }
            for (int a = 0; a < rows.Length; a++)
            {
                Theme.Write(g, numbered ? (a + 1).ToString() : rows[a].Name, Theme.Small, Theme.Text2, new RectangleF(left + cell * a, Px(46), cell, Px(18)), StringAlignment.Center, StringAlignment.Center);
                Theme.WriteLine(g, Label(a, numbered), Theme.Small, Theme.Text2, new RectangleF(r.X + Px(16), top + cell * a, left - r.X - Px(18), cell));
                double all = Math.Max(1, counts[a].Sum());
                for (int s = 0; s < rows.Length; s++)
                {
                    int n = counts[a][s];
                    // Green is right and amber is wrong. The square root keeps rare mistakes visible.
                    Color c = n == 0 ? Theme.Back : Theme.Mix(Theme.Surface3, a == s ? Theme.Green : Theme.Amber, 0.25 + 0.6 * Math.Sqrt(n / all));
                    var box = new RectangleF(left + cell * s + 1, top + cell * a + 1, cell - 2, cell - 2);
                    using (var b = new SolidBrush(c)) g.FillRectangle(b, box);
                    bool light = n > 0 && c.GetBrightness() > 0.42f;
                    Theme.Write(g, n.ToString("N0"), n > 0 ? Theme.Bold : Theme.Small, n == 0 ? Theme.LineStrong : light ? Theme.Back : Theme.Text, box, StringAlignment.Center, StringAlignment.Center);
                }
            }
        }

        void DrawTable(Graphics g, float x, float width, bool numbered)
        {
            Theme.Heading(g, counts == null ? Instead : "How good each answer is", x, Px(8));
            float[] at = { 0f, 0.42f, 0.56f, 0.74f, 0.89f, 1f };
            string[] heads = { "Answer", "Examples", "Precision", "Recall", "F1" };
            float y = Px(40), row = Math.Min(Px(32), (Height - y - Px(24)) / rows.Length);
            for (int c = 0; c < heads.Length; c++) Theme.WriteLine(g, heads[c], Theme.Small, Theme.Muted, new RectangleF(x + width * at[c], y, width * (at[c + 1] - at[c]) + Px(6), Px(20)));
            y += Px(24);
            for (int i = 0; i < rows.Length; i++, y += row)
            {
                Row w = rows[i];
                string[] cells = { Label(i, numbered), w.Rows, w.Precision, w.Recall, w.F1 };
                if (w.Weakest) using (var b = new SolidBrush(Theme.Surface3)) g.FillRectangle(b, x - Px(4), y, width + Px(4), row);
                for (int c = 0; c < cells.Length; c++)
                    Theme.WriteLine(g, cells[c], c == 0 ? Theme.Body : Theme.Mono, c == 0 || w.Weakest ? Theme.Text : Theme.Text2, new RectangleF(x + width * at[c], c == 0 ? y - Px(2) : y, width * (at[c + 1] - at[c]) - Px(4), row));
            }
        }
    }

    /// <summary>One card for each way to learn the same thing. Click a card to read how it decides.</summary>
    public sealed class MethodView : Canvas
    {
        public sealed class Card
        {
            public string Name, State;
            public double Practice = double.NaN, Unseen = double.NaN;
            /// <summary>Which side a point of the map is on. Only for lessons with a map.</summary>
            public Func<float[], int> Side;
            /// <summary>The same for a network with one output, where half or more means side 1.</summary>
            public Func<float[], float[]> Predict;
            internal Bitmap Map;
        }

        const int Grid = 48;
        Card[] cards = new Card[0];
        float[][] dots;
        int selected;
        public event Action<int> Picked;

        public MethodView() { SetStyle(ControlStyles.Selectable, true); TabStop = true; AccessibleName = "Methods"; }

        /// <summary>The dots are left out in lessons without a map.</summary>
        public void SetCards(Card[] all, float[][] rows) { Forget(); cards = all; dots = rows; selected = 0; Invalidate(); }

        void Forget() { foreach (Card c in cards) if (c.Map != null) { c.Map.Dispose(); c.Map = null; } }
        protected override void Dispose(bool disposing) { if (disposing) Forget(); base.Dispose(disposing); }

        public int Selected { get { return selected; } set { if (value < 0 || value >= cards.Length) return; selected = value; Invalidate(); if (Picked != null) Picked(value); } }

        public RectangleF BoxOf(int i)
        {
            float gap = Px(8), w = (Width - Px(32) - gap * (cards.Length - 1)) / Math.Max(1, cards.Length);
            return new RectangleF(Px(16) + i * (w + gap), Px(34), w, Height - Px(42));
        }

        int Find(Point p) { for (int i = 0; i < cards.Length; i++) if (BoxOf(i).Contains(p)) return i; return -1; }
        protected override void OnMouseDown(MouseEventArgs e) { Focus(); int i = Find(e.Location); if (i >= 0) Selected = i; base.OnMouseDown(e); }
        protected override void OnMouseMove(MouseEventArgs e) { Cursor = Find(e.Location) >= 0 ? Cursors.Hand : Cursors.Default; base.OnMouseMove(e); }
        protected override bool IsInputKey(Keys k) { return k == Keys.Left || k == Keys.Right || base.IsInputKey(k); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Left) Selected = selected - 1;
            if (e.KeyCode == Keys.Right) Selected = selected + 1;
            base.OnKeyDown(e);
        }

        static Bitmap MakeMap(Func<float[], int> side)
        {
            var map = new Bitmap(Grid, Grid, PixelFormat.Format32bppArgb);
            var pixels = new int[Grid * Grid];
            var at = new float[2];
            int red = Theme.Mix(Theme.Surface2, Theme.Red, 0.6).ToArgb(), blue = Theme.Mix(Theme.Surface2, Theme.Blue, 0.5).ToArgb();
            for (int y = 0; y < Grid; y++)
                for (int x = 0; x < Grid; x++)
                {
                    at[0] = ((x + 0.5f) / Grid - 0.08f) / 0.84f;
                    at[1] = ((Grid - y - 0.5f) / Grid - 0.08f) / 0.84f;
                    pixels[y * Grid + x] = side(at) == 1 ? red : blue;
                }
            var bits = map.LockBits(new Rectangle(0, 0, Grid, Grid), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
            Marshal.Copy(pixels, 0, bits.Scan0, pixels.Length);
            map.UnlockBits(bits);
            return map;
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            Theme.Heading(g, "Five ways to learn the same thing", Px(16), Px(10));
            if (cards.Length > 0) Theme.Write(g, "click a card to see how it decides", Theme.Small, Theme.Muted, new RectangleF(0, Px(8), Width - Px(16), Px(18)), StringAlignment.Far, StringAlignment.Near);
            for (int i = 0; i < cards.Length; i++)
            {
                Card c = cards[i];
                var r = BoxOf(i);
                using (var path = Theme.Round(r, Px(6)))
                {
                    using (var b = new SolidBrush(Theme.Surface2)) g.FillPath(b, path);
                    using (var p = new Pen(i == selected ? Theme.Amber : Theme.Line, i == selected ? Px(2) : 1)) g.DrawPath(p, path);
                }
                Theme.WriteLine(g, c.Name, Theme.Bold, Theme.Text, new RectangleF(r.X + Px(10), r.Y + Px(8), r.Width - Px(16), Px(22)));
                if (!string.IsNullOrEmpty(c.State))
                {
                    Theme.Write(g, c.State, Theme.Small, Theme.Muted, new RectangleF(r.X + Px(8), r.Y + Px(40), r.Width - Px(16), r.Height - Px(80)), StringAlignment.Center, StringAlignment.Center);
                    continue;
                }
                float side = r.Width - Px(20), y = r.Y + Px(40);
                if (c.Side != null || c.Predict != null)
                {
                    if (c.Map == null) c.Map = MakeMap(c.Side ?? (at => c.Predict(at)[0] >= 0.5f ? 1 : 0));
                    var m = new RectangleF(r.X + Px(10), y, side, side);
                    var mode = g.InterpolationMode; var offset = g.PixelOffsetMode;
                    g.InterpolationMode = InterpolationMode.NearestNeighbor; g.PixelOffsetMode = PixelOffsetMode.Half;
                    g.DrawImage(c.Map, m);
                    g.InterpolationMode = mode; g.PixelOffsetMode = offset;
                    float d = dots.Length <= 8 ? Px(5) : Px(2);
                    foreach (var dot in dots)
                        using (var b = new SolidBrush(dot[2] > 0.5f ? Theme.RedText : Color.FromArgb(150, 196, 250)))
                            g.FillEllipse(b, m.X + m.Width * (0.08f + 0.84f * dot[0]) - d, m.Bottom - m.Height * (0.08f + 0.84f * dot[1]) - d, d * 2, d * 2);
                    y = m.Bottom + Px(12);
                    Bar(g, "Right", c.Practice, r.X + Px(10), y, side, Theme.Green);
                    continue;
                }
                if (!double.IsNaN(c.Unseen))
                {
                    Theme.Write(g, Share(c.Unseen), Theme.Huge, Theme.Text, new RectangleF(r.X, y, r.Width, Px(70)), StringAlignment.Center, StringAlignment.Center);
                    Theme.Write(g, "of the unseen examples right", Theme.Small, Theme.Text2, new RectangleF(r.X + Px(4), y + Px(72), r.Width - Px(8), Px(36)), StringAlignment.Center, StringAlignment.Near);
                    y += Px(118);
                    Bar(g, "Unseen", c.Unseen, r.X + Px(10), y, side, Theme.Green);
                    y += Px(56);
                }
                Bar(g, "Practice", c.Practice, r.X + Px(10), y, side, Theme.LineStrong);
            }
        }

        static string Share(double v) { return Math.Clamp(Math.Round(v * 100), 0, v < 1 ? 99 : 100) + "%"; }

        static void Bar(Graphics g, string name, double share, float x, float y, float width, Color color)
        {
            Theme.Write(g, name, Theme.Small, Theme.Text2, new RectangleF(x, y, width, Px(18)), StringAlignment.Near, StringAlignment.Center);
            Theme.Write(g, Share(share), Theme.Mono, Theme.Text, new RectangleF(x, y, width, Px(18)), StringAlignment.Far, StringAlignment.Center);
            using (var b = new SolidBrush(Theme.Surface3)) g.FillRectangle(b, x, y + Px(22), width, Px(8));
            using (var b = new SolidBrush(color)) g.FillRectangle(b, x, y + Px(22), width * (float)Math.Clamp(share, 0, 1), Px(8));
        }
    }
}
