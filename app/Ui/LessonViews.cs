// The picture beside the network. Each kind of lesson has one.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Globalization;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace PSNeuron.Ui
{
    /// <summary>Loss over time. Click or drag to read a value.</summary>
    public sealed class LossView : Canvas
    {
        double[] history = new double[0], earlier = new double[0];
        int marked = -1;
        public string Label { get; set; }

        public LossView() { Label = "Loss"; }

        public void SetHistory(IList<double> values)
        {
            history = values.ToArray();
            if (marked >= history.Length) marked = -1;
            Invalidate();
        }

        /// <summary>Keeps the current line as a grey one, so the next run can be compared with it.</summary>
        public void KeepAsEarlier()
        {
            if (history.Length < 10 || history.Any(v => double.IsNaN(v) || double.IsInfinity(v))) return;
            earlier = history;
        }
        public void ForgetEarlier() { earlier = new double[0]; Invalidate(); }

        RectangleF Plot { get { return new RectangleF(Px(16), Px(36), Math.Max(1, Width - Px(32)), Math.Max(1, Height - Px(48))); } }

        public int IndexAt(int x)
        {
            if (history.Length == 0) return -1;
            return (int)Math.Round(Math.Clamp((x - Plot.X) / Plot.Width, 0, 1) * (history.Length - 1));
        }

        protected override void OnMouseDown(MouseEventArgs e) { marked = IndexAt(e.X); Invalidate(); base.OnMouseDown(e); }
        protected override void OnMouseMove(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { marked = IndexAt(e.X); Invalidate(); } base.OnMouseMove(e); }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            Theme.Heading(g, Label, Px(16), Px(12));
            if (history.Length == 0)
            {
                Theme.Write(g, "How wrong the guesses are.\nPress Train to see it fall.", Theme.Small, Theme.Muted, new RectangleF(0, Px(20), Width, Height - Px(20)), StringAlignment.Center, StringAlignment.Center);
                return;
            }
            var r = Plot;
            double top = Math.Max(1e-9, Math.Max(history.Max(), earlier.Length > 0 ? earlier.Max() : 0));
            if (earlier.Length > 1)
            {
                // Both lines share one scale, so the same epoch sits at the same place. A longer earlier run is cut off.
                int shown = Math.Min(earlier.Length, Math.Max(history.Length, 2)), dots = Math.Min(shown, Math.Max(2, (int)r.Width / 2));
                var old = new PointF[dots];
                for (int k = 0; k < dots; k++)
                {
                    int i = (int)((long)k * (shown - 1) / (dots - 1));
                    old[k] = new PointF(r.X + r.Width * i / Math.Max(1, history.Length - 1), r.Bottom - (float)(earlier[i] / top) * r.Height);
                }
                using (var p = new Pen(Theme.Muted, Px(1.5)) { DashStyle = DashStyle.Dash }) g.DrawLines(p, old);
                Theme.Write(g, "grey: the run before", Theme.MonoSmall, Theme.Muted, new RectangleF(r.X, r.Y - Px(2), r.Width, Px(16)), StringAlignment.Far, StringAlignment.Near);
            }
            int n = history.Length, points = Math.Min(n, Math.Max(2, (int)r.Width / 2));
            var line = new PointF[points];
            for (int k = 0; k < points; k++)
            {
                int i = points < 2 ? 0 : (int)((long)k * (n - 1) / (points - 1));
                line[k] = new PointF(r.X + r.Width * k / Math.Max(1, points - 1), r.Bottom - (float)(history[i] / top) * r.Height);
            }
            if (points > 1)
            {
                using (var path = new GraphicsPath())
                {
                    path.AddLines(line);
                    path.AddLine(r.Right, r.Bottom, r.X, r.Bottom);
                    using (var b = new LinearGradientBrush(new RectangleF(r.X, r.Y - 1, r.Width, r.Height + 2), Color.FromArgb(110, Theme.Red), Color.FromArgb(4, Theme.Red), 90f)) g.FillPath(b, path);
                }
                using (var p = new Pen(Theme.RedText, Px(2)) { LineJoin = LineJoin.Round }) g.DrawLines(p, line);
            }
            Theme.Glow(g, line[points - 1].X, line[points - 1].Y, Px(10), Theme.RedText, 200);
            using (var p = new Pen(Theme.Line)) g.DrawLine(p, r.X, r.Bottom, r.Right, r.Bottom);
            int at = marked >= 0 ? marked : n - 1;
            if (marked >= 0)
            {
                float x = r.X + r.Width * marked / Math.Max(1, n - 1);
                using (var p = new Pen(Theme.Amber, Px(1))) g.DrawLine(p, x, r.Y, x, r.Bottom);
            }
            string where = (at + 1).ToString("N0") + "   " + history[at].ToString("0.0000");
            if (g.MeasureString("epoch " + where, Theme.Mono).Width < Width - Px(90)) where = "epoch " + where;
            Theme.Write(g, where, Theme.Mono, marked >= 0 ? Theme.Amber : Theme.Text, new RectangleF(0, Px(10), Width - Px(16), Px(20)), StringAlignment.Far, StringAlignment.Near);
        }
    }

    /// <summary>Two colours of dots and the areas the network gives to each.</summary>
    public sealed class MapView : Canvas
    {
        const int Grid = 56;
        Func<float[], float[]> predict;
        float[][] dots = new float[0][];
        public bool CanDraw { get; set; }
        public string Hint { get; set; }
        /// <summary>x, y (0 to 1) and the colour, 0 or 1.</summary>
        public event Action<float, float, int> DotAdded;

        public void SetLesson(Func<float[], float[]> network, float[][] rows) { predict = network; dots = rows; Invalidate(); }

        RectangleF Area
        {
            get
            {
                float side = Math.Max(1, Math.Min(Width - Px(32), Height - Px(66)));
                return new RectangleF((Width - side) / 2, Px(38), side, side);
            }
        }

        static PointF Place(RectangleF r, float x, float y)
        {
            // A small margin keeps dots at 0 and 1 inside the picture.
            return new PointF(r.X + r.Width * (0.08f + 0.84f * x), r.Bottom - r.Height * (0.08f + 0.84f * y));
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            var r = Area;
            if (CanDraw && DotAdded != null && r.Contains(e.Location) && (e.Button == MouseButtons.Left || e.Button == MouseButtons.Right))
                DotAdded(((e.X - r.X) / r.Width - 0.08f) / 0.84f, ((r.Bottom - e.Y) / r.Height - 0.08f) / 0.84f, e.Button == MouseButtons.Left ? 1 : 0);
            base.OnMouseDown(e);
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            Theme.Heading(g, "What it has learned", Px(16), Px(14));
            if (predict == null) return;
            var r = Area;
            using (var map = new Bitmap(Grid, Grid, PixelFormat.Format32bppArgb))
            {
                var bits = map.LockBits(new Rectangle(0, 0, Grid, Grid), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
                var pixels = new int[Grid * Grid];
                var input = new float[2];
                for (int y = 0; y < Grid; y++)
                    for (int x = 0; x < Grid; x++)
                    {
                        input[0] = ((x + 0.5f) / Grid - 0.08f) / 0.84f;
                        input[1] = ((Grid - y - 0.5f) / Grid - 0.08f) / 0.84f;
                        double v = Math.Clamp(predict(input)[0], 0f, 1f);
                        Color c = v >= 0.5 ? Theme.Mix(Theme.Surface2, Theme.Red, 0.12 + (v - 0.5) * 1.3) : Theme.Mix(Theme.Surface2, Theme.Blue, 0.12 + (0.5 - v) * 1.1);
                        pixels[y * Grid + x] = c.ToArgb();
                    }
                Marshal.Copy(pixels, 0, bits.Scan0, pixels.Length);
                map.UnlockBits(bits);
                g.InterpolationMode = InterpolationMode.HighQualityBilinear;
                g.PixelOffsetMode = PixelOffsetMode.Half;
                using (var wrap = new ImageAttributes())
                {
                    wrap.SetWrapMode(WrapMode.TileFlipXY);
                    g.DrawImage(map, Rectangle.Round(r), 0, 0, Grid, Grid, GraphicsUnit.Pixel, wrap);
                }
                g.PixelOffsetMode = PixelOffsetMode.Default;
            }
            using (var p = new Pen(Theme.LineStrong)) g.DrawRectangle(p, r.X, r.Y, r.Width, r.Height);
            float d = dots.Length <= 8 ? Px(9) : Px(4.5);
            foreach (var dot in dots)
            {
                var c = Place(r, dot[0], dot[1]);
                using (var b = new SolidBrush(dot[2] > 0.5f ? Theme.RedText : Color.FromArgb(150, 196, 250))) g.FillEllipse(b, c.X - d, c.Y - d, d * 2, d * 2);
                using (var p = new Pen(Theme.Back, Px(1.5))) g.DrawEllipse(p, c.X - d, c.Y - d, d * 2, d * 2);
                if (dots.Length <= 8) Theme.Write(g, dot[2].ToString("0"), Theme.MonoSmall, Theme.Back, new RectangleF(c.X - d * 2, c.Y - d, d * 4, d * 2), StringAlignment.Center, StringAlignment.Center);
            }
            Theme.Write(g, Hint, Theme.Small, Theme.Muted, new RectangleF(Px(8), r.Bottom + Px(4), Width - Px(16), Px(20)), StringAlignment.Center, StringAlignment.Center);
        }
    }

    /// <summary>A line of real values with the network's guesses on top.</summary>
    public sealed class SeriesView : Canvas
    {
        double[] actual = new double[0], guess = new double[0], ahead = new double[0];
        public string Hint { get; set; }
        public string Unit { get; set; }
        /// <summary>A level worth watching, such as a full disk. NaN draws nothing.</summary>
        public double Limit { get; set; }
        /// <summary>Values from here on were hidden during training. -1 for none.</summary>
        public int HiddenFrom { get; set; }

        public SeriesView() { Limit = double.NaN; HiddenFrom = -1; Unit = ""; }

        /// <summary>Guesses line up with the actual values; NaN leaves a gap. Ahead starts at aheadFrom.</summary>
        public void SetSeries(double[] actualValues, double[] guesses, double[] aheadValues)
        {
            actual = actualValues; guess = guesses; ahead = aheadValues;
            Invalidate();
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            Theme.Heading(g, "Real values and guesses", Px(16), Px(14));
            if (actual.Length == 0) return;
            var r = new RectangleF(Px(50), Px(64), Math.Max(1, Width - Px(68)), Math.Max(1, Height - Px(96)));
            int start = HiddenFrom >= 0 ? HiddenFrom : actual.Length, total = Math.Max(actual.Length, start + ahead.Length);
            var all = actual.Concat(guess).Concat(ahead).Where(v => !double.IsNaN(v)).ToList();
            if (!double.IsNaN(Limit)) all.Add(Limit);
            double low = all.Min(), high = all.Max(), pad = Math.Max(1e-6, (high - low) * 0.06);
            low -= pad; high += pad;
            Func<int, double, PointF> at = (i, v) => new PointF(r.X + r.Width * i / Math.Max(1, total - 1), r.Bottom - (float)((v - low) / (high - low)) * r.Height);

            double tick = Math.Pow(10, Math.Floor(Math.Log10((high - low) / 3)));
            if ((high - low) / tick > 12) tick *= 5; else if ((high - low) / tick > 6) tick *= 2;
            for (double v = Math.Ceiling(low / tick) * tick; v <= high; v += tick)
            {
                float y = at(0, v).Y;
                using (var p = new Pen(Theme.Line)) g.DrawLine(p, r.X, y, r.Right, y);
                Theme.Write(g, v.ToString(tick >= 1 ? "0" : "0.0#"), Theme.MonoSmall, Theme.Muted, new RectangleF(0, y - Px(8), Px(44), Px(16)), StringAlignment.Far, StringAlignment.Center);
            }
            if (HiddenFrom >= 0 && HiddenFrom < actual.Length)
            {
                float x = at(HiddenFrom, low).X;
                using (var b = new SolidBrush(Color.FromArgb(16, 255, 255, 255))) g.FillRectangle(b, x, r.Y, at(actual.Length - 1, low).X - x, r.Height);
                Theme.Write(g, "hidden from it", Theme.MonoSmall, Theme.Muted, new RectangleF(x + Px(2), r.Y, Px(120), Px(16)), StringAlignment.Near, StringAlignment.Near);
            }
            if (!double.IsNaN(Limit))
            {
                float y = at(0, Limit).Y;
                using (var p = new Pen(Theme.Amber, Px(1.5)) { DashStyle = DashStyle.Dash }) g.DrawLine(p, r.X, y, r.Right, y);
                Theme.Write(g, "full: " + Limit.ToString("0") + " " + Unit, Theme.MonoSmall, Theme.Amber, new RectangleF(r.X + Px(4), y + Px(2), Px(140), Px(16)), StringAlignment.Near, StringAlignment.Near);
            }
            Line(g, actual, 0, Theme.Text2, 2, DashStyle.Solid, at);
            Line(g, guess, 0, Theme.Blue, 1.6, DashStyle.Solid, at);
            // Start from the last real value so the two lines join.
            Line(g, new[] { actual[start - 1] }.Concat(ahead).ToArray(), start - 1, Theme.RedText, 2.4, DashStyle.Solid, at);

            float lx = Px(16);
            foreach (var item in new[] { Tuple.Create(Theme.Text2, "real"), Tuple.Create(Theme.Blue, "next-step guess"), Tuple.Create(Theme.RedText, "forecast") })
            {
                using (var p = new Pen(item.Item1, Px(3))) g.DrawLine(p, lx, Px(46), lx + Px(16), Px(46));
                using (var b = new SolidBrush(Theme.Text2)) g.DrawString(item.Item2, Theme.MonoSmall, b, lx + Px(20), Px(39));
                lx += Px(34) + g.MeasureString(item.Item2, Theme.MonoSmall).Width;
            }
            Theme.Write(g, Hint, Theme.Small, Theme.Text2, new RectangleF(Px(8), Height - Px(26), Width - Px(16), Px(20)), StringAlignment.Center, StringAlignment.Center);
        }

        static void Line(Graphics g, double[] v, int from, Color color, double width, DashStyle dash, Func<int, double, PointF> at)
        {
            var part = new List<PointF>();
            using (var p = new Pen(color, Px(width)) { DashStyle = dash, LineJoin = LineJoin.Round })
                for (int i = 0; i <= v.Length; i++)
                {
                    if (i < v.Length && !double.IsNaN(v[i])) { part.Add(at(from + i, v[i])); continue; }
                    if (part.Count > 1) g.DrawLines(p, part.ToArray());
                    part.Clear();
                }
        }
    }

    /// <summary>A pad to draw a digit on, and how sure the network is about each one.</summary>
    public sealed class DigitView : Canvas
    {
        readonly List<List<float>> strokes = new List<List<float>>();
        List<float> current;
        float[] sample, answer = new float[10];
        public string Hint { get; set; }
        public event EventHandler Drawn;

        public DigitView() { AccessibleName = "Drawing pad"; }

        RectangleF Pad
        {
            get
            {
                float side = Math.Max(1, Math.Min(Width - Px(32), Height - Px(238)));
                return new RectangleF((Width - side) / 2, Px(38), side, side);
            }
        }

        /// <summary>The drawing, each stroke as x0, y0, x1, y1, ...</summary>
        public float[][] GetStrokes() { return strokes.Select(s => s.ToArray()).ToArray(); }
        public bool HasDrawing { get { return strokes.Count > 0; } }
        public void Clear() { strokes.Clear(); sample = null; answer = new float[10]; Invalidate(); }
        public void ShowSample(float[] pixels) { strokes.Clear(); sample = pixels; Invalidate(); }
        public void ShowAnswer(float[] shares) { answer = shares; Invalidate(); }

        /// <summary>Draws an ordinary 7, for the course.</summary>
        public void DrawSeven()
        {
            Clear();
            strokes.Add(new List<float> { 0.25f, 0.15f, 0.5f, 0.14f, 0.78f, 0.13f, 0.68f, 0.35f, 0.58f, 0.55f, 0.48f, 0.75f, 0.4f, 0.92f });
            if (Drawn != null) Drawn(this, EventArgs.Empty);
        }

        void Add(MouseEventArgs e)
        {
            var r = Pad;
            current.Add(Math.Clamp((e.X - r.X) / r.Width, 0, 1));
            current.Add(Math.Clamp((e.Y - r.Y) / r.Height, 0, 1));
            Invalidate();
            if (Drawn != null) Drawn(this, EventArgs.Empty);
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Left && Pad.Contains(e.Location))
            {
                sample = null;
                current = new List<float>();
                strokes.Add(current);
                Add(e);
            }
            base.OnMouseDown(e);
        }
        protected override void OnMouseMove(MouseEventArgs e) { if (current != null) Add(e); base.OnMouseMove(e); }
        protected override void OnMouseUp(MouseEventArgs e) { current = null; base.OnMouseUp(e); }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            Theme.Heading(g, "Draw a digit", Px(16), Px(14));
            var r = Pad;
            using (var b = new SolidBrush(Theme.Back)) g.FillRectangle(b, r);
            if (sample != null)
                for (int i = 0; i < 64; i++)
                    using (var b = new SolidBrush(Theme.Mix(Theme.Back, Color.White, sample[i]))) g.FillRectangle(b, r.X + r.Width * (i % 8) / 8, r.Y + r.Height * (i / 8) / 8, r.Width / 8 - 1, r.Height / 8 - 1);
            else if (strokes.Count == 0)
                Theme.Write(g, "Draw a number from 0 to 9 here", Theme.Body, Theme.Muted, r, StringAlignment.Center, StringAlignment.Center);
            using (var p = new Pen(Theme.Text, r.Width * 0.075f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
            using (var b = new SolidBrush(Theme.Text))
                foreach (var s in strokes)
                {
                    var pts = new PointF[s.Count / 2];
                    for (int i = 0; i < pts.Length; i++) pts[i] = new PointF(r.X + s[i * 2] * r.Width, r.Y + s[i * 2 + 1] * r.Height);
                    if (pts.Length > 1) g.DrawLines(p, pts);
                    else g.FillEllipse(b, pts[0].X - p.Width / 2, pts[0].Y - p.Width / 2, p.Width, p.Width);
                }
            using (var p = new Pen(Theme.LineStrong)) g.DrawRectangle(p, r.X, r.Y, r.Width, r.Height);

            float y = r.Bottom + Px(8);
            Theme.Write(g, Hint, Theme.Small, Theme.Text2, new RectangleF(Px(8), y, Width - Px(16), Px(20)), StringAlignment.Center, StringAlignment.Center);
            y += Px(26);
            int best = 0;
            for (int i = 1; i < 10; i++) if (answer[i] > answer[best]) best = i;
            bool any = answer.Any(v => v > 0);
            float row = (Height - y - Px(10)) / 10f, left = Px(150);
            Theme.Write(g, any ? best.ToString() : "?", Theme.Huge, any ? Theme.RedText : Theme.LineStrong, new RectangleF(Px(16), y, Px(100), row * 7), StringAlignment.Center, StringAlignment.Center);
            Theme.Write(g, any ? answer[best].ToString("P0") + " sure" : "no guess yet", Theme.Small, Theme.Text2, new RectangleF(Px(6), y + row * 7, Px(120), Px(20)), StringAlignment.Center, StringAlignment.Near);
            for (int i = 0; i < 10; i++)
            {
                float top = y + row * i;
                Theme.Write(g, i.ToString(), Theme.MonoSmall, i == best && any ? Theme.Text : Theme.Muted, new RectangleF(left - Px(22), top, Px(16), row), StringAlignment.Center, StringAlignment.Center);
                float w = Width - left - Px(20);
                using (var b = new SolidBrush(Theme.Surface2)) g.FillRectangle(b, left, top + 2, w, row - 4);
                using (var b = new SolidBrush(i == best ? Theme.RedFill : Theme.LineStrong)) g.FillRectangle(b, left, top + 2, w * answer[i], row - 4);
            }
        }
    }

    /// <summary>Server readings, what the network expected, and how surprised it has been lately.</summary>
    public sealed class HealthView : Canvas
    {
        const int Keep = 80;
        string[] names = new string[0];
        float[] reading = new float[0], expected = new float[0];
        readonly List<double> surprises = new List<double>();
        public double Limit { get; set; }
        public string Hint { get; set; }

        public void Clear() { surprises.Clear(); Invalidate(); }

        public void Show(string[] labels, float[] values, float[] repeated, double surprise, bool remember)
        {
            names = labels; reading = values; expected = repeated;
            if (remember || surprises.Count == 0) surprises.Add(surprise); else surprises[surprises.Count - 1] = surprise;
            if (surprises.Count > Keep) surprises.RemoveAt(0);
            Invalidate();
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            Theme.Heading(g, "Live readings", Px(16), Px(14));
            if (names.Length == 0) return;
            bool ready = Limit > 0, odd = ready && surprises[surprises.Count - 1] > Limit;
            string verdict = !ready ? "NOT TRAINED YET" : odd ? "UNUSUAL" : "NORMAL";
            Color tone = !ready ? Theme.Muted : odd ? Theme.RedText : Theme.Green;
            Theme.Write(g, verdict, Theme.Title, tone, new RectangleF(0, Px(8), Width - Px(16), Px(26)), StringAlignment.Far, StringAlignment.Center);

            float top = Px(46), chart = Px(120), row = (Height - top - chart - Px(56)) / names.Length, left = Px(116), w = Width - left - Px(64);
            for (int i = 0; i < names.Length; i++)
            {
                float y = top + row * i, h = Math.Min(row * 0.5f, Px(18)), gap = Math.Abs(reading[i] - expected[i]), by = y + (row - h) / 2;
                Theme.Write(g, names[i], Theme.Small, Theme.Text2, new RectangleF(Px(12), y, left - Px(18), row), StringAlignment.Near, StringAlignment.Center);
                using (var b = new SolidBrush(Theme.Surface3)) g.FillRectangle(b, left, by, w, h);
                using (var b = new SolidBrush(ready && gap > 0.12 ? Theme.Red : Theme.Mix(Theme.Surface3, Theme.Blue, 0.7))) g.FillRectangle(b, left, by, w * reading[i], h);
                using (var p = new Pen(Theme.Amber, Px(2.5))) g.DrawLine(p, left + w * expected[i], by - Px(4), left + w * expected[i], by + h + Px(4));
                Theme.Write(g, reading[i].ToString("P0"), Theme.Mono, Theme.Text, new RectangleF(left + w, y, Px(58), row), StringAlignment.Far, StringAlignment.Center);
            }

            var r = new RectangleF(Px(16), Height - chart - Px(28), Width - Px(32), chart);
            Theme.Write(g, "Bar: reading.  Amber line: what the network expected.", Theme.Small, Theme.Muted, new RectangleF(Px(8), r.Y - Px(24), Width - Px(16), Px(18)), StringAlignment.Center, StringAlignment.Center);
            using (var b = new SolidBrush(Theme.Back)) g.FillRectangle(b, r);
            double most = Math.Max(surprises.Max(), ready ? Limit * 2.5 : 0.01) * 1.05;
            float step = r.Width / Keep;
            for (int i = 0; i < surprises.Count; i++)
            {
                float h = (float)(surprises[i] / most) * (r.Height - Px(4));
                using (var b = new SolidBrush(ready && surprises[i] > Limit ? Theme.RedText : Theme.LineStrong)) g.FillRectangle(b, r.X + step * i, r.Bottom - h, Math.Max(1, step - Px(1)), h);
            }
            if (ready)
            {
                float y = r.Bottom - (float)(Limit / most) * (r.Height - Px(4));
                using (var p = new Pen(Theme.Amber, Px(1.5)) { DashStyle = DashStyle.Dash }) g.DrawLine(p, r.X, y, r.Right, y);
            }
            Theme.Write(g, "surprise", Theme.MonoSmall, Theme.Muted, new RectangleF(r.X + Px(4), r.Y + Px(2), Px(90), Px(16)), StringAlignment.Near, StringAlignment.Near);
            Theme.Write(g, Hint, Theme.Small, Theme.Text2, new RectangleF(Px(8), Height - Px(24), Width - Px(16), Px(20)), StringAlignment.Center, StringAlignment.Center);
        }
    }
}
