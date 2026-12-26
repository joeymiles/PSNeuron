// The guide at the bottom of the window, and the chart that compares settings.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Linq;

namespace PSNeuron.Ui
{
    /// <summary>Teaches: a step of the course, or the coach's view of the current run.</summary>
    public sealed class GuidePanel : Canvas
    {
        string kicker = "", title = "", body = "", why = "", task = "", curve;
        bool done;
        Color accent = Theme.Red;
        double sum = double.NaN;

        /// <summary>The height kept free at the bottom for buttons.</summary>
        public int ButtonRoom { get; set; }

        /// <summary>Set the activation function to draw and where the chosen neuron is on it.</summary>
        public void SetCurve(string activation, double at) { curve = string.IsNullOrEmpty(activation) ? null : activation; sum = at; Invalidate(); }

        public void Show(string smallHeading, string heading, string text, string reason, string todo, bool isDone, Color edge)
        {
            kicker = smallHeading; title = heading; body = Theme.Signs(text); why = Theme.Signs(reason); task = Theme.Signs(todo); done = isDone; accent = edge;
            AccessibleName = heading + ". " + body + " " + why + " " + task;
            Invalidate();
        }

        public string Heading { get { return title; } }
        public string Body { get { return body; } }
        public bool Done { get { return done; } }

        int CurveWidth { get { return curve == null ? 0 : Px(140); } }

        /// <summary>How tall the words are, so the tests can check that they fit.</summary>
        public float TextHeight(Graphics g) { return Words(g, FittingFont(g), false); }
        public float TextRoom { get { return Height - ButtonRoom; } }

        // In a small window, long texts use slightly smaller letters rather than being cut off.
        Font FittingFont(Graphics g) { return Words(g, Theme.Body, false) <= TextRoom ? Theme.Body : Theme.Small; }

        float Words(Graphics g, Font font, bool draw)
        {
            float x = Px(18), width = Width - Px(34) - CurveWidth, y = Px(28);
            y = Flow(g, title, Theme.Lead, Theme.Text, x, y, width, draw) + Px(3);
            y = Flow(g, body, font, Theme.Text2, x, y, width, draw) + Px(4);
            if (why.Length > 0) y = Flow(g, "Why: " + why, font, Theme.Text2, x, y, width, draw) + Px(4);
            if (task.Length > 0)
            {
                Color c = done ? Theme.Green : Theme.Amber;
                if (draw)
                {
                    float cy = y + Px(9);
                    using (var p = new Pen(c, Px(2)))
                    {
                        if (done) g.DrawLines(p, new[] { new PointF(x + Px(1), cy), new PointF(x + Px(5), cy + Px(4)), new PointF(x + Px(12), cy - Px(5)) });
                        else g.DrawLines(p, new[] { new PointF(x + Px(2), cy - Px(5)), new PointF(x + Px(8), cy), new PointF(x + Px(2), cy + Px(5)) });
                    }
                }
                y = Flow(g, task, font == Theme.Body ? Theme.Bold : font, c, x + Px(18), y, width - Px(18), draw);
            }
            return y;
        }

        static float Flow(Graphics g, string text, Font font, Color color, float x, float y, float width, bool draw)
        {
            if (text.Length == 0) return y;
            float height = g.MeasureString(text, font, (int)width).Height;
            if (draw) Theme.Write(g, text, font, color, new RectangleF(x, y, width, height + 1), StringAlignment.Near, StringAlignment.Near);
            return y + height;
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            using (var b = new SolidBrush(accent)) g.FillRectangle(b, 0, 0, Px(3), Height);
            Theme.Heading(g, kicker, Px(18), Px(11));
            Words(g, FittingFont(g), true);
            if (curve != null) DrawCurve(g);
        }

        static double Bend(string kind, double x)
        {
            switch (kind)
            {
                case "Sigmoid": return 1 / (1 + Math.Exp(-x));
                case "tanh": return Math.Tanh(x);
                case "ReLU": return Math.Max(0, x);
                case "Leaky ReLU": return x < 0 ? 0.01 * x : x;
                case "GELU": return 0.5 * x * (1 + Math.Tanh(Math.Sqrt(2 / Math.PI) * (x + 0.044715 * x * x * x)));
                default: return x;
            }
        }

        void DrawCurve(Graphics g)
        {
            var r = new RectangleF(Width - CurveWidth - Px(6), Px(32), CurveWidth - Px(10), Px(92));
            Theme.Write(g, curve, Theme.MonoSmall, Theme.Text2, new RectangleF(r.X, Px(12), r.Width, Px(16)), StringAlignment.Center, StringAlignment.Near);
            using (var b = new SolidBrush(Theme.Back)) g.FillRectangle(b, r);
            bool relu = curve == "ReLU" || curve == "Leaky ReLU" || curve == "GELU", wide = relu || curve == "Linear";
            const double reach = 5;
            double low = curve == "Sigmoid" ? -0.15 : relu ? -0.7 : wide ? -5 : -1.2, high = wide ? 5 : 1.2;
            Func<double, double, PointF> at = (a, v) => new PointF(r.X + (float)((Math.Clamp(a, -reach, reach) + reach) / (2 * reach)) * r.Width, r.Bottom - (float)((Math.Clamp(v, low, high) - low) / (high - low)) * r.Height);
            using (var p = new Pen(Theme.LineStrong)) { g.DrawLine(p, at(-reach, 0), at(reach, 0)); g.DrawLine(p, at(0, low), at(0, high)); }
            var line = Enumerable.Range(0, 61).Select(i => { double a = -reach + i / 6.0; return at(a, Bend(curve, a)); }).ToArray();
            using (var p = new Pen(Theme.RedText, Px(2)) { LineJoin = LineJoin.Round }) g.DrawLines(p, line);
            if (double.IsNaN(sum) || double.IsInfinity(sum)) return;
            double said = Bend(curve, sum);
            PointF dot = at(sum, said);
            using (var p = new Pen(Theme.Amber, Px(1)) { DashStyle = DashStyle.Dot }) g.DrawLine(p, dot, at(sum, 0));
            using (var b = new SolidBrush(Theme.Amber)) g.FillEllipse(b, dot.X - Px(4), dot.Y - Px(4), Px(8), Px(8));
            Theme.Write(g, "sum " + sum.ToString("0.00") + "\nsays " + said.ToString("0.00"), Theme.MonoSmall, Theme.Amber, new RectangleF(r.X - Px(8), r.Bottom + Px(4), r.Width + Px(16), Px(32)), StringAlignment.Center, StringAlignment.Near);
        }
    }

    /// <summary>One line per setting: how much of the error is left after each epoch.</summary>
    public sealed class RaceView : Canvas
    {
        public sealed class Row
        {
            public string Label, Score, Ready, Worked, Verdict;
            public double[] Left = new double[0];
        }

        public static readonly Color[] Colors = { Theme.Blue, Theme.Amber, Theme.Green, Theme.RedText, Theme.Violet };
        Row[] rows = new Row[0];
        int epochs = 1;
        public string ScoreTitle { get; set; }
        public string GoalTitle { get; set; } = "90% less error by";

        public void SetRows(Row[] lanes, int allEpochs) { rows = lanes; epochs = allEpochs; Invalidate(); }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            float table = Px(26) + rows.Length * Px(26) + Px(6);
            var r = new RectangleF(Px(16), Px(34), Width - Px(32), Height - table - Px(66));
            Theme.Heading(g, "Error left, epoch by epoch", Px(16), Px(10));
            Theme.Write(g, "lower is better", Theme.Small, Theme.Muted, new RectangleF(0, Px(8), Width - Px(16), Px(18)), StringAlignment.Far, StringAlignment.Near);
            using (var b = new SolidBrush(Theme.Back)) g.FillRectangle(b, r);
            const double top = 1.25;
            Func<double, float> down = v => r.Bottom - Px(3) - (float)(Math.Clamp(v, 0, top) / top) * (r.Height - Px(6));
            using (var p = new Pen(Theme.Muted, Px(1)) { DashStyle = DashStyle.Dash }) g.DrawLine(p, r.X, down(1), r.Right, down(1));
            Theme.Write(g, "always guessing the average", Theme.Small, Theme.Muted, new RectangleF(r.X + Px(6), down(1) - Px(18), r.Width - Px(12), Px(17)), StringAlignment.Far, StringAlignment.Near);
            for (int k = 0; k < rows.Length; k++)
            {
                double[] v = rows[k].Left;
                int end = Array.FindIndex(v, double.IsNaN);
                if (end < 0) end = v.Length;
                if (end < 2) continue;
                int points = Math.Min(end, Math.Max(2, (int)r.Width / 2));
                var line = new PointF[points];
                for (int i = 0; i < points; i++)
                {
                    int e = (int)((long)i * (end - 1) / (points - 1));
                    line[i] = new PointF(r.X + r.Width * e / Math.Max(1, epochs - 1), down(v[e]));
                }
                using (var p = new Pen(Colors[k % Colors.Length], Px(2.2)) { LineJoin = LineJoin.Round }) g.DrawLines(p, line);
            }
            Theme.Write(g, "epoch 1", Theme.Small, Theme.Muted, new RectangleF(r.X, r.Bottom + Px(3), r.Width, Px(18)), StringAlignment.Near, StringAlignment.Near);
            Theme.Write(g, "epoch " + epochs.ToString("N0"), Theme.Small, Theme.Muted, new RectangleF(r.X, r.Bottom + Px(3), r.Width, Px(18)), StringAlignment.Far, StringAlignment.Near);

            float y = r.Bottom + Px(26);
            float[] at = { 0.03f, 0.23f, 0.36f, 0.52f, 0.64f };
            string[] heads = { "", ScoreTitle, GoalTitle, "Starts OK", "In the coach's words" };
            Action<int, string, Font, Color, float> cell = (c, text, font, color, cy) =>
            {
                float left = r.X + r.Width * at[c], right = c + 1 < at.Length ? r.X + r.Width * at[c + 1] : r.Right;
                Theme.Write(g, text, font, color, new RectangleF(left, cy, right - left, Px(20)), StringAlignment.Near, StringAlignment.Center);
            };
            for (int c = 0; c < heads.Length; c++) cell(c, heads[c], Theme.Small, Theme.Muted, y);
            y += Px(24);
            for (int k = 0; k < rows.Length; k++, y += Px(26))
            {
                using (var b = new SolidBrush(Colors[k % Colors.Length])) g.FillRectangle(b, r.X, y + Px(8), Px(14), Px(4));
                string[] cells = { rows[k].Label, rows[k].Score, rows[k].Ready, rows[k].Worked, rows[k].Verdict };
                for (int c = 0; c < cells.Length; c++) cell(c, cells[c] ?? "", c == 0 ? Theme.Bold : Theme.Body, c == 0 ? Theme.Text : Theme.Text2, y);
            }
        }
    }
}
