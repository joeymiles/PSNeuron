// The pictures beside the network in the two lessons that work with text.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Linq;
using System.Windows.Forms;

namespace PSNeuron.Ui
{
    /// <summary>A picture with a box to type or paste into at the top.</summary>
    public abstract class TextCanvas : Canvas
    {
        public TextBox Box { get; private set; }
        protected virtual int BoxHeight { get { return Px(70); } }

        protected TextCanvas(string name)
        {
            AccessibleName = name;
            Box = new TextBox
            {
                Multiline = true, BorderStyle = BorderStyle.None, BackColor = Theme.Back, ForeColor = Theme.Text, Font = Theme.Body,
                AccessibleName = name, HideSelection = false, MaxLength = 6000
            };
            Theme.DarkScrollBars(Box);
            Box.GotFocus += delegate { Invalidate(); };
            Box.LostFocus += delegate { Invalidate(); };
            Controls.Add(Box);
        }

        protected override void OnResize(EventArgs e)
        {
            base.OnResize(e);
            if (Box != null) Box.SetBounds(Px(22), Px(43), Math.Max(1, Width - Px(44)), BoxHeight - Px(10));
        }

        /// <summary>The frame around the box, in the colors of the rest of the window.</summary>
        protected void DrawBox(Graphics g)
        {
            using (var path = Theme.Round(new RectangleF(Px(16), Px(38), Width - Px(32), BoxHeight), Px(5)))
            {
                using (var b = new SolidBrush(Theme.Back)) g.FillPath(b, path);
                using (var p = new Pen(Box.Focused ? Theme.Amber : Theme.LineStrong)) g.DrawPath(p, path);
            }
        }

        protected float BelowBox { get { return Px(38) + BoxHeight + Px(8); } }

        /// <summary>Draws a word in a small frame and returns where the next one can start.</summary>
        protected static float Chip(Graphics g, string text, float x, float y, Color edge, Color ink)
        {
            float w = g.MeasureString(text, Theme.Small).Width + Px(10);
            using (var path = Theme.Round(new RectangleF(x, y, w, Px(22)), Px(4)))
            {
                using (var b = new SolidBrush(Theme.Mix(Theme.Surface2, edge, 0.22))) g.FillPath(b, path);
                using (var p = new Pen(edge)) g.DrawPath(p, path);
            }
            Theme.Write(g, text, Theme.Small, ink, new RectangleF(x, y, w, Px(22)), StringAlignment.Center, StringAlignment.Center);
            return x + w + Px(5);
        }

        protected static void Bar(Graphics g, string name, double share, float x, float y, float width, float height, float nameWidth, bool first)
        {
            Theme.WriteLine(g, name, Theme.Small, first ? Theme.Text : Theme.Text2, new RectangleF(x, y, nameWidth, height));
            float left = x + nameWidth + Px(4), room = width - nameWidth - Px(50), h = Math.Min(height - Px(5), Px(16)), top = y + (height - h) / 2;
            using (var b = new SolidBrush(Theme.Surface3)) g.FillRectangle(b, left, top, room, h);
            using (var b = new SolidBrush(first ? Theme.RedFill : Theme.LineStrong)) g.FillRectangle(b, left, top, room * (float)share, h);
            Theme.Write(g, share.ToString("P0"), Theme.MonoSmall, first ? Theme.Text : Theme.Muted, new RectangleF(left + room, y, Px(46), height), StringAlignment.Far, StringAlignment.Center);
        }
    }

    /// <summary>The start of a sentence, and how likely the network finds each next word.</summary>
    public sealed class WordView : TextCanvas
    {
        const int Rows = 8;
        string[] seen = new string[0], likely = new string[0];
        bool[] known = new bool[0];
        double[] shares = new double[0];
        int lookBack = 3, over = -1;
        bool trained;
        public string Hint { get; set; }
        /// <summary>A click on one of the guesses.</summary>
        public event Action<string> WordPicked;

        public WordView() : base("Start of a sentence") { }

        public void ShowGuess(int places, string[] words, bool[] isKnown, string[] next, double[] nextShares, bool isTrained)
        {
            lookBack = places; seen = words; known = isKnown; likely = next; shares = nextShares; trained = isTrained;
            Invalidate();
        }

        RectangleF Row(int i)
        {
            float top = BelowBox + Px(82), h = Math.Min(Px(30), (Height - Px(28) - top) / Rows);
            return new RectangleF(Px(16), top + h * i, Width - Px(32), h);
        }
        int RowAt(Point p) { for (int i = 0; i < Math.Min(Rows, likely.Length); i++) if (Row(i).Contains(p)) return i; return -1; }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            int now = RowAt(e.Location);
            if (now != over) { over = now; Cursor = now >= 0 ? Cursors.Hand : Cursors.Default; Invalidate(); }
            base.OnMouseMove(e);
        }
        protected override void OnMouseLeave(EventArgs e) { over = -1; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            int i = RowAt(e.Location);
            if (i >= 0 && WordPicked != null) WordPicked(likely[i]);
            base.OnMouseDown(e);
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            Theme.Heading(g, "Start a sentence", Px(16), Px(14));
            DrawBox(g);
            float y = BelowBox;
            Theme.Write(g, lookBack == 1 ? "It sees only the last word:" : "It sees only the last " + lookBack + " words:", Theme.Small, Theme.Text2, new RectangleF(Px(16), y, Width - Px(32), Px(18)), StringAlignment.Near, StringAlignment.Center);
            float x = Px(16);
            if (seen.Length == 0) Theme.Write(g, "none, so this is how a sentence starts", Theme.Small, Theme.Muted, new RectangleF(x, y + Px(20), Width - Px(32), Px(22)), StringAlignment.Near, StringAlignment.Center);
            for (int i = 0; i < seen.Length; i++) x = Chip(g, known[i] ? seen[i] : seen[i] + " (new to it)", x, y + Px(20), known[i] ? Theme.Red : Theme.Amber, known[i] ? Theme.Text : Theme.Amber);
            Theme.Write(g, trained ? "What it expects next. Click a word to add it." : "Not trained yet, so these are random.", Theme.Small, Theme.Text2, new RectangleF(Px(16), y + Px(58), Width - Px(32), Px(18)), StringAlignment.Near, StringAlignment.Center);
            for (int i = 0; i < Math.Min(Rows, likely.Length); i++)
            {
                var r = Row(i);
                if (i == over) using (var b = new SolidBrush(Theme.Surface2)) g.FillRectangle(b, r);
                Bar(g, likely[i] == "." ? "(end of sentence)" : likely[i] == "," ? "(comma)" : likely[i], shares[i], r.X, r.Y, r.Width, r.Height, Px(120), i == 0);
            }
            Theme.Write(g, Hint, Theme.Small, Theme.Text2, new RectangleF(Px(8), Height - Px(24), Width - Px(16), Px(20)), StringAlignment.Center, StringAlignment.Center);
        }
    }

    /// <summary>A support report with its likely causes, or all reports as dots on a map.</summary>
    public sealed class CauseView : TextCanvas
    {
        static readonly Color[] Colors = {
            Theme.Blue, Theme.Amber, Theme.Green, Color.FromArgb(190, 140, 240), Color.FromArgb(90, 210, 215), Theme.RedText,
            Color.FromArgb(240, 140, 60), Color.FromArgb(240, 150, 200), Color.FromArgb(200, 215, 90), Color.FromArgb(150, 160, 175), Color.FromArgb(120, 130, 250), Color.FromArgb(200, 160, 120)
        };
        string[] causes = new string[0], words = new string[0];
        double[] shares = new double[0];
        float[] clues = new float[0];
        string check = "", fix = "", answer = "", reading = "";
        bool? right;
        bool trained;
        float[][] dots = new float[0][];
        int[] groups = new int[0];
        string[] groupNames = new string[0];
        float[] here;
        bool map;

        /// <summary>How many names on the map cover a dot or another name, for the tests.</summary>
        public int NamesInTheWay { get; private set; }

        public bool ShowMap { get { return map; } set { map = value; Invalidate(); } }

        // A small window needs the room for the fix.
        protected override int BoxHeight { get { return (int)Math.Clamp(Height * 0.19, Px(56), Px(110)); } }

        public CauseView() : base("Support report") { Box.Font = Theme.Small; Box.TextChanged += delegate { FitScrollBar(); }; }

        // A scroll bar only when the report is longer than the box.
        void FitScrollBar()
        {
            int height = TextRenderer.MeasureText(Box.Text + "\n", Box.Font, new Size(Math.Max(1, Box.Width - Px(20)), 0), TextFormatFlags.WordBreak | TextFormatFlags.TextBoxControl).Height;
            var bars = height > Box.Height + Box.Font.Height ? ScrollBars.Vertical : ScrollBars.None;
            if (Box.ScrollBars == bars) return;
            int at = Box.SelectionStart;
            Box.ScrollBars = bars;
            Box.SelectionStart = at;
        }
        protected override void OnResize(EventArgs e) { base.OnResize(e); if (Box != null) FitScrollBar(); }

        public void ShowCauses(string[] likely, double[] likelyShares, string[] decided, float[] strength, string howMuch, string knownAnswer, bool? isRight, string checkText, string fixText, bool isTrained)
        {
            causes = likely; shares = likelyShares; words = decided; clues = strength; reading = howMuch; answer = knownAnswer; right = isRight; check = checkText; fix = fixText; trained = isTrained;
            Invalidate();
        }

        /// <summary>Places are across and up in any scale. The last argument is the report in the box.</summary>
        public void SetMap(float[][] places, int[] cause, string[] names, float[] report)
        {
            dots = places; groups = cause; groupNames = names; here = report;
            Invalidate();
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Surface);
            Theme.Heading(g, "Paste or type a report", Px(16), Px(14));
            DrawBox(g);
            if (map) DrawMap(g); else DrawAnswer(g, true, Rows(g));
        }

        /// <summary>How much room the answer needs from the top, to check that it all fits.</summary>
        public float ContentHeight(Graphics g) { return DrawAnswer(g, false, Rows(g)); }

        // A long fix in a small window gets the room of the less likely causes.
        int Rows(Graphics g) { int rows = 3; while (rows > 1 && DrawAnswer(g, false, rows) > Height) rows--; return rows; }

        float DrawAnswer(Graphics g, bool draw, int rows)
        {
            float y = BelowBox, x = Px(16), w = Width - Px(32);
            if (draw)
            {
                for (int i = 0; i < Math.Min(rows, causes.Length); i++) Bar(g, causes[i], shares[i], x, y + Px(21) * i, w, Px(21), Px(164), i == 0);
                y += Px(21) * rows + Px(3);
                if (!trained)
                {
                    Theme.Write(g, "Not trained yet, so this is a random guess. Press Train.", Theme.Small, Theme.Text2, new RectangleF(x, y, w, Px(20)), StringAlignment.Near, StringAlignment.Center);
                    return y;
                }
                Theme.Write(g, "Words that decided it", Theme.Small, Theme.Text2, new RectangleF(x, y, w, Px(18)), StringAlignment.Near, StringAlignment.Center);
                Theme.Write(g, reading, Theme.MonoSmall, Theme.Muted, new RectangleF(x, y, w, Px(18)), StringAlignment.Far, StringAlignment.Center);
                float cx = x;
                for (int i = 0; i < words.Length; i++)
                {
                    if (cx + g.MeasureString(words[i], Theme.Small).Width + Px(10) > Width - Px(12)) break;
                    cx = Chip(g, words[i], cx, y + Px(20), clues[i] > 0 ? Theme.Red : Theme.Blue, Theme.Text);
                }
                if (words.Length == 0) Theme.Write(g, "none: it knows no word of this report", Theme.Small, Theme.Amber, new RectangleF(x, y + Px(20), w, Px(22)), StringAlignment.Near, StringAlignment.Center);
            }
            else y += Px(21) * rows + Px(3);
            y += Px(47);
            if (!string.IsNullOrEmpty(answer))
            {
                if (draw) Theme.Write(g, answer, Theme.Small, right == true ? Theme.Green : Theme.Amber, new RectangleF(x, y, w, Px(18)), StringAlignment.Near, StringAlignment.Center);
                y += Px(20);
            }
            if (string.IsNullOrEmpty(fix)) return y;
            if (draw) using (var p = new Pen(Theme.Line)) g.DrawLine(p, x, y, x + w, y);
            y += Px(5);
            y = Part(g, "Check it, with your own names", check, Theme.MonoSmall, x, y, w, draw);
            return Part(g, "Fix, written by a person", fix, Theme.Small, x, y, w, draw);
        }

        static float Part(Graphics g, string title, string text, Font font, float x, float y, float w, bool draw)
        {
            if (string.IsNullOrEmpty(text)) return y;
            float h = g.MeasureString(text, font, (int)w).Height;
            if (draw)
            {
                Theme.Write(g, title, Theme.Small, Theme.Amber, new RectangleF(x, y, w, Px(17)), StringAlignment.Near, StringAlignment.Near);
                Theme.Write(g, text, font, Theme.Text, new RectangleF(x, y + Px(16), w, h + Px(2)), StringAlignment.Near, StringAlignment.Near);
            }
            return y + Px(16) + h + Px(4);
        }

        // Each name goes to the free place nearest to its dots, clear of every dot and other name.
        // On a crowded map an early name can take the only room a later one has, so other orders get a try too.
        Dictionary<int, RectangleF> PlaceNames(Graphics g, RectangleF r, List<PointF> points, RectangleF ring)
        {
            var kinds = Enumerable.Range(0, groupNames.Length).Where(k => groups.Contains(k)).ToList();
            Dictionary<int, RectangleF> best = null;
            double least = double.MaxValue;
            for (int turn = 0; turn < Math.Max(1, kinds.Count); turn++)
            {
                double total = 0;
                var placed = new Dictionary<int, RectangleF>();
                foreach (int k in kinds.Skip(turn).Concat(kinds.Take(turn)))
                {
                    double cost;
                    placed[k] = PlaceName(g.MeasureString(groupNames[k], Theme.Small), r, points.Where((p, i) => groups[i] == k).ToList(), points, placed.Values.Append(ring).ToList(), out cost);
                    total += cost;
                }
                if (total < least) { least = total; best = placed; }
                NamesInTheWay = best.Count(a => points.Any(a.Value.Contains) || a.Value.IntersectsWith(ring) || best.Any(b => b.Key != a.Key && b.Value.IntersectsWith(a.Value)));
                if (NamesInTheWay == 0) break;
            }
            return best;
        }

        static RectangleF PlaceName(SizeF size, RectangleF r, List<PointF> mine, List<PointF> points, List<RectangleF> taken, out double least)
        {
            float cx = mine.Average(p => p.X), cy = mine.Average(p => p.Y);
            var best = RectangleF.Empty;
            least = double.MaxValue;
            for (float y = r.Y + 2; y + size.Height < r.Bottom - 2; y += Px(3))
                for (float x = r.X + 2; x + size.Width < r.Right - 2; x += Px(5))
                {
                    var box = new RectangleF(x, y, size.Width, size.Height);
                    double dx = Math.Max(0, Math.Max(x - cx, cx - x - size.Width)), dy = y + size.Height / 2 - cy;
                    double cost = Math.Sqrt(dx * dx + dy * dy) / Px(1);
                    if (cost >= least) continue;
                    cost += 5000 * taken.Count(t => t.IntersectsWith(box));
                    if (cost >= least) continue;
                    // Touching a dot's edge is bad, covering its middle is worse.
                    var near = RectangleF.Inflate(box, Px(4), Px(3));
                    foreach (var p in points) if (near.Contains(p)) cost += box.Contains(p) ? 2000 : 300;
                    if (cost < least) { least = cost; best = box; }
                }
            return best;
        }

        void DrawMap(Graphics g)
        {
            var r = new RectangleF(Px(16), BelowBox + Px(2), Width - Px(32), Height - BelowBox - Px(28));
            using (var b = new SolidBrush(Theme.Back)) g.FillRectangle(b, r);
            using (var p = new Pen(Theme.LineStrong)) g.DrawRectangle(p, r.X, r.Y, r.Width, r.Height);
            Theme.Write(g, trained ? "Dots: practice reports. Amber ring: the report above." : "Not trained yet, so the causes are still mixed up.", Theme.Small, Theme.Text2, new RectangleF(Px(8), Height - Px(24), Width - Px(16), Px(20)), StringAlignment.Center, StringAlignment.Center);
            if (dots.Length == 0) return;
            float left = dots.Min(d => d[0]), right = dots.Max(d => d[0]), low = dots.Min(d => d[1]), high = dots.Max(d => d[1]);
            // Where the names don't fit between the dots, the dots move closer together until there is room at the edges.
            Func<float[], PointF> at = null;
            Dictionary<int, RectangleF> names = null;
            for (int squeeze = 0; squeeze < 4 && (names == null || NamesInTheWay > 0); squeeze++)
            {
                var inner = RectangleF.Inflate(r, -Px(40) - squeeze * r.Width / 20, -Px(20) - squeeze * r.Height / 14);
                at = d => new PointF(
                    Math.Clamp(inner.X + inner.Width * (d[0] - left) / Math.Max(1e-6f, right - left), r.X + Px(8), r.Right - Px(8)),
                    Math.Clamp(inner.Bottom - inner.Height * (d[1] - low) / Math.Max(1e-6f, high - low), r.Y + Px(8), r.Bottom - Px(8)));
                names = PlaceNames(g, r, dots.Select(at).ToList(), here == null ? RectangleF.Empty : RectangleF.Inflate(new RectangleF(at(here), SizeF.Empty), Px(11), Px(11)));
            }
            for (int i = 0; i < dots.Length; i++)
            {
                var c = at(dots[i]);
                using (var b = new SolidBrush(Colors[groups[i] % Colors.Length])) g.FillEllipse(b, c.X - Px(4), c.Y - Px(4), Px(8), Px(8));
            }
            foreach (var name in names) Theme.Write(g, groupNames[name.Key], Theme.Small, Colors[name.Key % Colors.Length], RectangleF.Inflate(name.Value, 1, 1), StringAlignment.Center, StringAlignment.Center);
            if (here != null)
            {
                var c = at(here);
                using (var p = new Pen(Theme.Amber, Px(3))) g.DrawEllipse(p, c.X - Px(9), c.Y - Px(9), Px(18), Px(18));
            }
        }
    }
}
