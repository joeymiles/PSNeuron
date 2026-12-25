// The picture of the network: neurons, connections, and the signal moving through them.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.Linq;
using System.Windows.Forms;

namespace PSNeuron.Ui
{
    /// <summary>Layers count from 0 (the inputs). Index is the neuron within the layer.</summary>
    public sealed class NetworkView : Canvas
    {
        const int MostNodes = 14, MostEdges = 160, MostAnswers = 8;
        struct Edge { public PointF A, B; public int Layer, To, From; public float Weight; }

        int[] sizes = new int[0];
        Func<float[][]> readWeights;
        float[][] values;
        readonly List<Edge> edges = new List<Edge>();
        PointF[][] places = new PointF[0][];
        float radius = 20;
        Bitmap paper;
        float phase;
        string hover = "";
        Point mouse;

        public string[] InputNames { get; set; }
        public string[] OutputNames { get; set; }
        /// <summary>Draws the inputs as a square picture with this many cells a side. 0 draws neurons.</summary>
        public int InputPicture { get; set; }
        /// <summary>
        /// For inputs that are nearly all 0, such as one per word: draws only the ones that are on,
        /// and of many outputs only the largest.
        /// </summary>
        public bool OnlyActive { get; set; }
        public bool Flowing { get; set; }
        string tip;
        public string Tip { get { return tip; } set { tip = Theme.Signs(value); } }
        public int SelectedLayer { get; set; }
        public int SelectedIndex { get; set; }
        public int WalkLayer { get; set; }
        public int WalkIndex { get; set; }
        public int WalkFrom { get; set; }

        public event Action<int, int> NodeClicked;
        public event Action<int, int, int> EdgeClicked;
        public event Action<int, int> NodeMenu;
        /// <summary>Layer, index, from. From is -1 for a neuron; layer is -1 for nothing.</summary>
        public event Action<int, int, int> Hovered;

        public NetworkView() { SelectedLayer = -1; WalkLayer = -1; WalkFrom = -1; BackColor = Theme.Back; }

        public void Connect(int[] layerSizes, Func<float[][]> weights)
        {
            sizes = layerSizes;
            readWeights = weights;
            values = null;
            hover = "";
            Tip = null;
            Invalidate();
        }

        /// <summary>What each neuron said, inputs first.</summary>
        public void ShowValues(float[][] said)
        {
            values = said;
            if (OnlyActive)
            {
                active = Enumerable.Range(0, said[0].Length).Where(i => said[0][i] != 0).Take(MostNodes).ToArray();
                float[] last = said[said.Length - 1];
                answers = last.Length <= MostNodes ? null : Enumerable.Range(0, last.Length).OrderByDescending(i => last[i]).Take(MostAnswers).OrderBy(i => i).ToArray();
            }
            Invalidate();
        }

        // Which neuron stands at a place in the picture. Everywhere outside Arrange, a neuron goes by its real number.
        int[] active = new int[0], answers;
        int[] PickedIn(int layer) { return !OnlyActive ? null : layer == 0 ? active : layer == sizes.Length - 1 ? answers : null; }
        int NeuronAt(int layer, int place) { var p = PickedIn(layer); return p == null ? place : p[place]; }

        /// <summary>Moves the signal along the connections by one frame.</summary>
        public void Step() { phase = (phase + 0.035f) % 1f; Invalidate(); }

        protected override void Dispose(bool disposing)
        {
            if (disposing && paper != null) paper.Dispose();
            base.Dispose(disposing);
        }

        int VisibleIn(int layer) { var p = PickedIn(layer); return p != null ? p.Length : layer == 0 && InputPicture > 0 ? sizes[0] : Math.Min(sizes[layer], MostNodes); }

        void Arrange()
        {
            float left = Px(InputPicture > 0 ? 130 : 108), right = Width - Px(OnlyActive ? 126 : 108), top = Px(44), bottom = Height - Px(34);
            int most = 1;
            for (int l = 0; l < sizes.Length; l++) if (!(l == 0 && InputPicture > 0)) most = Math.Max(most, VisibleIn(l));
            radius = Math.Clamp((bottom - top) / most * 0.4f, Px(8), Px(24));
            places = new PointF[sizes.Length][];
            for (int l = 0; l < sizes.Length; l++)
            {
                int n = VisibleIn(l);
                places[l] = new PointF[n];
                float x = left + (right - left) * l / Math.Max(1, sizes.Length - 1);
                if (l == 0 && InputPicture > 0)
                {
                    float side = Px(150), cell = side / InputPicture, oy = (top + bottom - side) / 2;
                    for (int i = 0; i < n; i++)
                        places[l][i] = new PointF(Px(24) + cell * (i % InputPicture + 0.5f), oy + cell * (i / InputPicture + 0.5f));
                    continue;
                }
                float gap = Math.Min((bottom - top) / n, Px(110));
                for (int i = 0; i < n; i++) places[l][i] = new PointF(x, (top + bottom) / 2 + (i - (n - 1) / 2f) * gap);
            }

            edges.Clear();
            float[][] w = readWeights();
            for (int l = 0; l + 1 < sizes.Length; l++)
            {
                var layer = new List<Edge>();
                for (int to = 0; to < places[l + 1].Length; to++)
                    for (int from = 0; from < places[l].Length; from++)
                        {
                        int t = NeuronAt(l + 1, to), f = NeuronAt(l, from);
                        layer.Add(new Edge { A = places[l][from], B = places[l + 1][to], Layer = l + 1, To = t, From = f, Weight = w[l][t * (sizes[l] + 1) + f] });
                    }
                bool picked = SelectedLayer == l + 1;
                if (layer.Count > MostEdges)
                    layer = layer.OrderByDescending(e => Math.Abs(e.Weight) + (picked && e.To == SelectedIndex ? 100 : 0)).Take(MostEdges).ToList();
                edges.AddRange(layer.OrderBy(e => Math.Abs(e.Weight)));
            }
        }

        bool Lit(Edge e) { return e.Layer == WalkLayer && e.To == WalkIndex && e.From == WalkFrom; }

        protected override void Draw(Graphics g)
        {
            if (paper == null || paper.Size != Size)
            {
                if (paper != null) paper.Dispose();
                paper = new Bitmap(Width, Height);
                using (var p = Graphics.FromImage(paper))
                using (var b = new SolidBrush(Color.FromArgb(34, 37, 43)))
                {
                    p.Clear(Theme.Back);
                    for (int y = Px(20); y < Height; y += Px(28)) for (int x = Px(20); x < Width; x += Px(28)) p.FillRectangle(b, x, y, Px(1), Px(1));
                }
            }
            g.DrawImageUnscaled(paper, 0, 0);
            Theme.Heading(g, "Network", Px(16), Px(14));
            if (readWeights == null || values == null) return;
            Arrange();

            using (var pen = new Pen(Color.White) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                foreach (var e in edges)
                {
                    double size = Math.Min(1, Math.Sqrt(Math.Abs(e.Weight) / 4));
                    bool mine = SelectedLayer == e.Layer && SelectedIndex == e.To;
                    Color c = e.Weight >= 0 ? Theme.Red : Theme.Blue;
                    int alpha = (int)(24 + 190 * size) / (edges.Count > 150 && !mine ? 2 : 1);
                    if (size > 0.55 && edges.Count < 90) { pen.Color = Color.FromArgb(36, c); pen.Width = Px(3 + 7 * size); g.DrawLine(pen, e.A, e.B); }
                    if (Lit(e)) { alpha = 255; c = Theme.Amber; }
                    pen.Color = Color.FromArgb(Math.Min(255, mine ? alpha + 60 : alpha), c);
                    pen.Width = Math.Max(1f, Px(Lit(e) ? 4 : 0.6 + 2.8 * size));
                    g.DrawLine(pen, e.A, e.B);
                }

            if (Flowing) DrawSignal(g);
            for (int l = 0; l < sizes.Length; l++)
            {
                if (l == 0 && InputPicture > 0) { DrawPicture(g, values[0]); continue; }
                for (int i = 0; i < places[l].Length; i++) DrawNode(g, l, NeuronAt(l, i), values[l][NeuronAt(l, i)], places[l][i]);
                float middle = places[l].Length > 0 ? places[l][0].X : Px(108);
                if (places[l].Length < sizes[l])
                    Theme.Write(g, "+" + (sizes[l] - places[l].Length) + (OnlyActive && l == 0 ? " at 0" : " more"), Theme.MonoSmall, Theme.Muted, new RectangleF(middle - Px(50), Height - Px(32), Px(100), Px(16)), StringAlignment.Center, StringAlignment.Center);
            }
            DrawLegend(g);
            DrawTip(g);
        }

        void DrawSignal(Graphics g)
        {
            int every = Math.Max(1, edges.Count / 70);
            for (int i = 0; i < edges.Count; i += every)
            {
                var e = edges[edges.Count - 1 - i];
                float strength = Math.Min(1, Math.Abs(e.Weight * values[e.Layer - 1][e.From]));
                if (strength < 0.08f) continue;
                float t = (phase + i * 0.137f) % 1f, x = e.A.X + (e.B.X - e.A.X) * t, y = e.A.Y + (e.B.Y - e.A.Y) * t, r = Px(1.5 + 2 * strength);
                using (var b = new SolidBrush(Color.FromArgb((int)(90 + 165 * strength), e.Weight >= 0 ? Color.FromArgb(255, 120, 96) : Color.FromArgb(200, 224, 255)))) g.FillEllipse(b, x - r, y - r, r * 2, r * 2);
            }
        }

        void DrawPicture(Graphics g, float[] v)
        {
            float cell = places[0][1].X - places[0][0].X;
            for (int i = 0; i < v.Length; i++)
                using (var b = new SolidBrush(Theme.Mix(Theme.Surface2, Color.White, v[i])))
                    g.FillRectangle(b, places[0][i].X - cell / 2, places[0][i].Y - cell / 2, cell - 1, cell - 1);
            float side = cell * InputPicture;
            Theme.Write(g, sizes[0] + " inputs", Theme.MonoSmall, Theme.Muted, new RectangleF(places[0][0].X - cell / 2, places[0][0].Y + side, side, Px(18)), StringAlignment.Center, StringAlignment.Center);
        }

        void DrawNode(Graphics g, int layer, int i, float value, PointF p)
        {
            float r = radius;
            double strength = Math.Min(1, Math.Abs(value));
            if (strength > 0.25) Theme.Glow(g, p.X, p.Y, r * 2.1f, value >= 0 ? Theme.RedText : Theme.Blue, (int)(120 * strength));
            using (var b = new SolidBrush(Theme.Heat(Math.Clamp(value, -1f, 1f)))) g.FillEllipse(b, p.X - r, p.Y - r, r * 2, r * 2);
            bool selected = layer == SelectedLayer && i == SelectedIndex, walking = layer == WalkLayer && i == WalkIndex && WalkFrom < 0;
            using (var pen = new Pen(selected || walking ? Theme.Amber : Theme.LineStrong, Px(selected || walking ? 2.5 : 1.2))) g.DrawEllipse(pen, p.X - r, p.Y - r, r * 2, r * 2);
            if (walking) using (var pen = new Pen(Color.FromArgb(120, Theme.Amber), Px(2))) g.DrawEllipse(pen, p.X - r - Px(6), p.Y - r - Px(6), r * 2 + Px(12), r * 2 + Px(12));
            if (r >= Px(15)) Theme.Write(g, value.ToString("0.00", CultureInfo.CurrentCulture), Theme.MonoSmall, value < -0.6f ? Theme.Back : Color.White, new RectangleF(p.X - r * 1.5f, p.Y - r, r * 3, r * 2), StringAlignment.Center, StringAlignment.Center);
            string[] names = layer == 0 ? InputNames : layer == sizes.Length - 1 ? OutputNames : null;
            if (names != null && i < names.Length)
            {
                var box = layer == 0 ? new RectangleF(Px(4), p.Y - Px(24), p.X - r - Px(10), Px(48)) : new RectangleF(p.X + r + Px(6), p.Y - Px(24), Width - p.X - r - Px(8), Px(48));
                Theme.WriteName(g, names[i], Theme.Text2, box, layer == 0 ? StringAlignment.Far : StringAlignment.Near);
            }
        }

        void DrawLegend(Graphics g)
        {
            float x = Px(100), y = Px(14);
            foreach (var item in new[] { Tuple.Create(Theme.Red, "adds"), Tuple.Create(Theme.Blue, "subtracts") })
            {
                using (var p = new Pen(item.Item1, Px(3))) g.DrawLine(p, x, y + Px(8), x + Px(16), y + Px(8));
                using (var b = new SolidBrush(Theme.Muted)) g.DrawString(item.Item2, Theme.MonoSmall, b, x + Px(20), y + Px(1));
                x += Px(70);
            }
        }

        void DrawTip(Graphics g)
        {
            if (string.IsNullOrEmpty(Tip)) return;
            int width = Px(270);
            var size = g.MeasureString(Tip, Theme.Small, width - Px(20));
            float h = size.Height + Px(14), x = Math.Clamp(mouse.X + Px(16), 0, Math.Max(0, Width - width - Px(4))), y = Math.Clamp(mouse.Y + Px(16), 0, Math.Max(0, Height - h - Px(4)));
            using (var path = Theme.Round(new RectangleF(x, y, width, h), Px(6)))
            {
                using (var b = new SolidBrush(Color.FromArgb(244, Theme.Surface2))) g.FillPath(b, path);
                using (var p = new Pen(Theme.LineStrong)) g.DrawPath(p, path);
            }
            Theme.Write(g, Tip, Theme.Small, Theme.Text, new RectangleF(x + Px(10), y + Px(7), width - Px(20), h), StringAlignment.Near, StringAlignment.Near);
        }

        // ---- pointing ------------------------------------------------------

        public Point PlaceOf(int layer, int index)
        {
            Arrange();
            var p = PickedIn(layer);
            return Point.Round(places[layer][p == null ? index : Array.IndexOf(p, index)]);
        }

        /// <summary>Returns { layer, index, from }, or { -1, -1, -1 } when nothing is there.</summary>
        public int[] Find(int x, int y)
        {
            for (int l = 0; l < places.Length; l++)
                for (int i = 0; i < places[l].Length; i++)
                {
                    float dx = places[l][i].X - x, dy = places[l][i].Y - y, r = l == 0 && InputPicture > 0 ? Px(9) : radius + Px(3);
                    if (dx * dx + dy * dy <= r * r) return new[] { l, NeuronAt(l, i), -1 };
                }
            double best = Px(6);
            int[] found = { -1, -1, -1 };
            foreach (var e in edges)
            {
                double vx = e.B.X - e.A.X, vy = e.B.Y - e.A.Y, len = vx * vx + vy * vy;
                double t = Math.Clamp(((x - e.A.X) * vx + (y - e.A.Y) * vy) / Math.Max(1e-6, len), 0, 1);
                double d = Math.Sqrt(Math.Pow(e.A.X + t * vx - x, 2) + Math.Pow(e.A.Y + t * vy - y, 2));
                if (d < best) { best = d; found = new[] { e.Layer, e.To, e.From }; }
            }
            return found;
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            mouse = e.Location;
            var f = Find(e.X, e.Y);
            string key = string.Join(",", f);
            if (key != hover)
            {
                hover = key;
                Cursor = f[0] > 0 ? Cursors.Hand : Cursors.Default;
                if (Hovered != null) Hovered(f[0], f[1], f[2]);
            }
            if (!string.IsNullOrEmpty(Tip)) Invalidate();
            base.OnMouseMove(e);
        }

        protected override void OnMouseLeave(EventArgs e) { hover = ""; Tip = null; Invalidate(); base.OnMouseLeave(e); }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            var f = Find(e.X, e.Y);
            if (f[0] > 0)
            {
                if (f[2] >= 0) { if (EdgeClicked != null) EdgeClicked(f[0], f[1], f[2]); }
                else if (e.Button == MouseButtons.Right) { if (NodeMenu != null) NodeMenu(f[0], f[1]); }
                else if (NodeClicked != null) NodeClicked(f[0], f[1]);
            }
            base.OnMouseDown(e);
        }
    }
}
