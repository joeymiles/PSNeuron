// The window's look: colors, fonts and the small controls. Everything here only draws and
// reports clicks. What the numbers mean is decided in the PowerShell files.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace PSNeuron.Ui
{
    public static class Theme
    {
        public static readonly Color Back = Color.FromArgb(15, 16, 19);
        public static readonly Color Surface = Color.FromArgb(22, 24, 28);
        public static readonly Color Surface2 = Color.FromArgb(28, 31, 36);
        public static readonly Color Surface3 = Color.FromArgb(40, 44, 51);
        public static readonly Color Line = Color.FromArgb(43, 47, 54);
        public static readonly Color LineStrong = Color.FromArgb(72, 78, 89);
        public static readonly Color Text = Color.FromArgb(236, 238, 241);
        public static readonly Color Text2 = Color.FromArgb(195, 200, 208);
        public static readonly Color Muted = Color.FromArgb(154, 162, 174);
        public static readonly Color Red = Color.FromArgb(212, 32, 32);
        public static readonly Color RedFill = Color.FromArgb(200, 30, 30);
        public static readonly Color RedText = Color.FromArgb(255, 56, 48);
        public static readonly Color Blue = Color.FromArgb(110, 164, 230);
        public static readonly Color Amber = Color.FromArgb(242, 185, 85);
        public static readonly Color Violet = Color.FromArgb(182, 146, 242);
        public static readonly Color Green = Color.FromArgb(84, 200, 130);

        /// <summary>1 at normal size, 2 on a screen set to 200%.</summary>
        public static float Scale = 1f;
        public static Font Body, Small, Bold, Mono, MonoSmall, Title, Huge, Lead;

        public static int Px(double v) { return (int)Math.Round(v * Scale); }

        public static void Start(float scale)
        {
            Scale = scale;
            string mono = Pick("Cascadia Mono", "Consolas", "Liberation Mono", "Courier New");
            string ui = Pick("Segoe UI", "Liberation Sans", "Arial");
            Body = Make(ui, 13, FontStyle.Regular);
            Small = Make(ui, 12, FontStyle.Regular);
            Bold = Make(ui, 13, FontStyle.Bold);
            Lead = Make(ui, 16, FontStyle.Bold);
            Mono = Make(mono, 13, FontStyle.Regular);
            MonoSmall = Make(mono, 11, FontStyle.Regular);
            Title = Make(mono, 17, FontStyle.Bold);
            Huge = Make(mono, 46, FontStyle.Bold);
        }

        /// <summary>The mark from the header, for the title bar and the taskbar.</summary>
        public static Icon MakeIcon()
        {
            using (var b = new Bitmap(64, 64))
            {
                using (var g = Graphics.FromImage(b))
                {
                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    using (var path = Round(new RectangleF(0, 0, 63, 63), 14)) using (var f = new SolidBrush(Back)) g.FillPath(f, path);
                    using (var p = new Pen(Red, 6)) { g.DrawLine(p, 16, 14, 44, 32); g.DrawLine(p, 16, 50, 44, 32); }
                    using (var f = new SolidBrush(Text)) { g.FillEllipse(f, 8, 6, 16, 16); g.FillEllipse(f, 8, 42, 16, 16); }
                    using (var f = new SolidBrush(RedText)) g.FillEllipse(f, 32, 20, 24, 24);
                }
                return Icon.FromHandle(b.GetHicon());
            }
        }

        static Font Make(string family, float size, FontStyle style)
        {
            return new Font(family, size * Scale, style, GraphicsUnit.Pixel);
        }

        static string Pick(params string[] names)
        {
            using (var installed = new InstalledFontCollection())
                foreach (string n in names)
                    foreach (var f in installed.Families)
                        if (string.Equals(f.Name, n, StringComparison.OrdinalIgnoreCase)) return n;
            return FontFamily.GenericSansSerif.Name;
        }

        public static Color Mix(Color a, Color b, double t)
        {
            t = Math.Clamp(t, 0, 1);
            return Color.FromArgb((int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));
        }

        /// <summary>Dark at 0, red towards 1, blue towards -1.</summary>
        public static Color Heat(double v)
        {
            return v >= 0 ? Mix(Surface3, Red, v) : Mix(Surface3, Blue, -v);
        }

        public static GraphicsPath Round(RectangleF r, float radius)
        {
            float d = Math.Min(radius * 2, Math.Min(r.Width, r.Height));
            var p = new GraphicsPath();
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        public static void Quality(Graphics g)
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        }

        public static void Glow(Graphics g, float x, float y, float radius, Color color, int alpha)
        {
            using (var path = new GraphicsPath())
            {
                path.AddEllipse(x - radius, y - radius, radius * 2, radius * 2);
                using (var brush = new PathGradientBrush(path))
                {
                    brush.CenterColor = Color.FromArgb(alpha, color);
                    brush.SurroundColors = new[] { Color.FromArgb(0, color) };
                    g.FillPath(brush, path);
                }
            }
        }

        public static void Write(Graphics g, string text, Font font, Color color, RectangleF box, StringAlignment across, StringAlignment down)
        {
            using (var brush = new SolidBrush(color))
            using (var format = new StringFormat())
            {
                format.Alignment = across;
                format.LineAlignment = down;
                format.Trimming = StringTrimming.EllipsisCharacter;
                g.DrawString(text, font, brush, box, format);
            }
        }

        /// <summary>One line. What doesn't fit ends in three dots.</summary>
        public static void WriteLine(Graphics g, string text, Font font, Color color, RectangleF box)
        {
            using (var brush = new SolidBrush(color))
            using (var format = new StringFormat { LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap }) g.DrawString(text, font, brush, box, format);
        }

        /// <summary>A name beside a neuron or a weight. Letters get a little smaller when a long word would be split in two.</summary>
        public static void WriteName(Graphics g, string text, Color color, RectangleF box, StringAlignment across)
        {
            float widest = 1;
            foreach (string word in text.Split(' ')) widest = Math.Max(widest, g.MeasureString(word, MonoSmall).Width);
            if (widest < box.Width) { Write(g, text, MonoSmall, color, box, across, StringAlignment.Center); return; }
            using (var small = new Font(MonoSmall.FontFamily, Math.Max(8 * Scale, MonoSmall.Size * box.Width / widest * 0.97f), FontStyle.Regular, GraphicsUnit.Pixel))
                Write(g, text, small, color, box, across, StringAlignment.Center);
        }

        /// <summary>Gives negative numbers in a sentence a real minus sign. A hyphen lets the line break between it and the number.</summary>
        public static string Signs(string text) { return System.Text.RegularExpressions.Regex.Replace(text ?? "", @"(?<![\w.)])-(?=\d)", "\u2212"); }

        public static void Heading(Graphics g, string text, float x, float y)
        {
            using (var b = new SolidBrush(Red)) g.FillRectangle(b, x, y + Px(3), Px(3), Px(11));
            using (var b = new SolidBrush(Text2)) g.DrawString(text.ToUpperInvariant(), MonoSmall, b, x + Px(8), y + Px(1));
        }

        [DllImport("dwmapi.dll")]
        static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);

        [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
        static extern int SetWindowTheme(IntPtr window, string app, string ids);

        /// <summary>Asks Windows for dark scroll bars. Where it can't, they stay light.</summary>
        public static void DarkScrollBars(Control control)
        {
            control.HandleCreated += delegate { try { SetWindowTheme(control.Handle, "DarkMode_Explorer", null); } catch (Exception) { } };
        }

        /// <summary>Asks Windows for a dark title bar. Older versions ignore it.</summary>
        public static void DarkTitleBar(Form form)
        {
            try { int on = 1; DwmSetWindowAttribute(form.Handle, 20, ref on, 4); }
            catch (DllNotFoundException) { }
            catch (EntryPointNotFoundException) { }
        }
    }

    /// <summary>A flicker-free surface that draws itself.</summary>
    public abstract class Canvas : Control
    {
        protected Canvas()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                     ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            BackColor = Theme.Surface;
            ForeColor = Theme.Text;
        }

        protected static int Px(double v) { return Theme.Px(v); }

        protected override void OnPaint(PaintEventArgs e)
        {
            if (Width < 10 || Height < 10) return;
            var clock = System.Diagnostics.Stopwatch.StartNew();
            Theme.Quality(e.Graphics);
            DrawAll(e.Graphics);
            DrawTime = clock.Elapsed.TotalMilliseconds;
        }

        void DrawAll(Graphics g)
        {
            Draw(g);
            if (!spot || SpotOutside) return;
            using (var path = Theme.Round(new RectangleF(Px(1), Px(1), Width - Px(3), Height - Px(3)), Px(6)))
            using (var p = new Pen(Theme.Amber, Px(2.5))) g.DrawPath(p, path);
        }

        bool spot;
        /// <summary>Puts an amber frame around the control, to point a learner at it.</summary>
        public bool Spot { get { return spot; } set { if (spot == value) return; spot = value; Invalidate(); if (SpotOutside) FrameAround(); } }

        /// <summary>Controls whose text reaches their edge have the frame drawn around them instead.</summary>
        protected virtual bool SpotOutside { get { return false; } }
        Control framed;
        void FrameAround()
        {
            if (framed != null) { framed.Paint -= PaintFrame; framed.Invalidate(); framed = null; }
            if (!spot || Parent == null) return;
            framed = Parent;
            framed.Paint += PaintFrame;
            framed.Invalidate();
        }
        void PaintFrame(object sender, PaintEventArgs e)
        {
            Theme.Quality(e.Graphics);
            using (var path = Theme.Round(new RectangleF(Left - Px(5), Top - Px(2), Width + Px(10), Height + Px(4)), Px(6)))
            using (var p = new Pen(Theme.Amber, Px(2))) e.Graphics.DrawPath(p, path);
        }
        protected override void OnMove(EventArgs e) { base.OnMove(e); if (framed != null) framed.Invalidate(); }
        protected override void OnResize(EventArgs e) { base.OnResize(e); if (framed != null) framed.Invalidate(); }

        /// <summary>Milliseconds the last redraw took.</summary>
        public double DrawTime { get; private set; }

        protected abstract void Draw(Graphics g);

        /// <summary>Draws the control into a picture, which is how the tests look at it.</summary>
        public Bitmap Snapshot()
        {
            var b = new Bitmap(Math.Max(10, Width), Math.Max(10, Height));
            using (var g = Graphics.FromImage(b)) { g.Clear(BackColor); Theme.Quality(g); DrawAll(g); }
            return b;
        }
    }

    public sealed class FlatButton : Canvas
    {
        bool over, down, isChecked;
        public bool Primary { get; set; }
        public bool Tab { get; set; }
        public bool Checked { get { return isChecked; } set { isChecked = value; Invalidate(); } }

        public FlatButton()
        {
            SetStyle(ControlStyles.Selectable, true);
            TabStop = true;
            Cursor = Cursors.Hand;
            AccessibleRole = AccessibleRole.PushButton;
        }

        protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { over = false; down = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { down = true; Focus(); Invalidate(); base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { down = false; Invalidate(); base.OnMouseUp(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        protected override void OnTextChanged(EventArgs e) { AccessibleName = Text; Invalidate(); base.OnTextChanged(e); }
        protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Enter) { OnClick(EventArgs.Empty); e.Handled = true; }
            base.OnKeyDown(e);
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Parent == null ? Theme.Surface : Parent.BackColor);
            var box = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            // Leave messages can get lost while a lesson loads, so check where the mouse really is.
            bool over = this.over && ClientRectangle.Contains(PointToClient(MousePosition));
            Color fill, edge, text;
            if (Primary) { fill = Theme.RedFill; edge = Theme.Red; text = Color.White; }
            else if (Tab && isChecked) { fill = Theme.Surface3; edge = Theme.Surface3; text = Theme.Text; }
            else if (Tab) { fill = Parent == null ? Theme.Surface : Parent.BackColor; edge = fill; text = Theme.Muted; }
            else { fill = isChecked ? Theme.Surface3 : Theme.Surface2; edge = Theme.LineStrong; text = Theme.Text; }
            if (over && Enabled) { fill = Theme.Mix(fill, Color.White, down ? 0.02 : 0.08); if (Tab) text = Theme.Text; }
            if (!Enabled) { fill = Theme.Surface2; edge = Theme.Line; text = Theme.LineStrong; }
            using (var path = Theme.Round(box, Px(6)))
            {
                using (var b = new SolidBrush(fill)) g.FillPath(b, path);
                using (var p = new Pen(edge)) g.DrawPath(p, path);
                if (Focused && ShowFocusCues) using (var p = new Pen(Theme.Amber, Px(1.5))) g.DrawPath(p, path);
            }
            if (isChecked) using (var b = new SolidBrush(Theme.RedText)) g.FillRectangle(b, Px(10), Height - Px(3), Width - Px(20), Px(3));
            Theme.Write(g, Text, Primary ? Theme.Bold : Theme.Body, text, new RectangleF(0, 0, Width, Height), StringAlignment.Center, StringAlignment.Center);
        }
    }

    /// <summary>A drop-down list in the window's own colors.</summary>
    public sealed class Choice : Canvas
    {
        sealed class Colors : ProfessionalColorTable
        {
            public override Color ToolStripDropDownBackground { get { return Theme.Surface2; } }
            public override Color MenuItemSelected { get { return Theme.RedFill; } }
            public override Color MenuItemBorder { get { return Theme.RedFill; } }
            public override Color MenuBorder { get { return Theme.LineStrong; } }
            public override Color ImageMarginGradientBegin { get { return Theme.Surface2; } }
            public override Color ImageMarginGradientMiddle { get { return Theme.Surface2; } }
            public override Color ImageMarginGradientEnd { get { return Theme.Surface2; } }
        }

        int index;
        public string[] Items { get; set; }
        public event EventHandler SelectedIndexChanged;

        public Choice()
        {
            SetStyle(ControlStyles.Selectable, true);
            TabStop = true;
            Items = new string[0];
            Cursor = Cursors.Hand;
            AccessibleRole = AccessibleRole.ComboBox;
        }

        public static ContextMenuStrip DarkMenu()
        {
            return new ContextMenuStrip { Renderer = new ToolStripProfessionalRenderer(new Colors()), BackColor = Theme.Surface2, ForeColor = Theme.Text, Font = Theme.Body, ShowImageMargin = false };
        }

        public string SelectedItem
        {
            get { return Items[index]; }
            set { SelectedIndex = Array.IndexOf(Items, value); }
        }

        public int SelectedIndex
        {
            get { return index; }
            set
            {
                if (value < 0 || value >= Items.Length || value == index) return;
                index = value;
                Invalidate();
                if (SelectedIndexChanged != null) SelectedIndexChanged(this, EventArgs.Empty);
            }
        }

        void Open()
        {
            var menu = DarkMenu();
            for (int i = 0; i < Items.Length; i++)
            {
                int pick = i;
                var item = menu.Items.Add(Items[i], null, (s, e) => SelectedIndex = pick);
                item.ForeColor = Theme.Text;
                item.AutoSize = false;
                item.Size = new Size(Width - Px(4), Px(28));
            }
            menu.Closed += (s, e) => BeginInvoke(new Action(menu.Dispose));
            menu.Show(this, 0, Height);
        }

        protected override void OnMouseDown(MouseEventArgs e) { Focus(); Open(); base.OnMouseDown(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        protected override bool IsInputKey(Keys k) { return k == Keys.Up || k == Keys.Down || base.IsInputKey(k); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Down) SelectedIndex = index + 1;
            if (e.KeyCode == Keys.Up) SelectedIndex = index - 1;
            if (e.KeyCode == Keys.Enter) Open();
            base.OnKeyDown(e);
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Parent == null ? Theme.Surface : Parent.BackColor);
            using (var path = Theme.Round(new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f), Px(6)))
            {
                using (var b = new SolidBrush(Theme.Surface2)) g.FillPath(b, path);
                using (var p = new Pen(Focused ? Theme.Amber : Theme.LineStrong)) g.DrawPath(p, path);
            }
            if (Items.Length > 0) Theme.Write(g, Items[index], Theme.Body, Theme.Text, new RectangleF(Px(10), 0, Width - Px(30), Height), StringAlignment.Near, StringAlignment.Center);
            float x = Width - Px(16), y = Height / 2f;
            using (var p = new Pen(Theme.Muted, Px(1.6))) g.DrawLines(p, new[] { new PointF(x - Px(4), y - Px(2)), new PointF(x, y + Px(2)), new PointF(x + Px(4), y - Px(2)) });
        }
    }

    /// <summary>A labelled slider. Set Values to snap to a list of steps.</summary>
    public sealed class Slider : Canvas
    {
        double value;
        double[] steps;
        public string Caption { get; set; }
        public string Format { get; set; }
        public event EventHandler ValueChanged;

        protected override bool SpotOutside { get { return true; } }

        public Slider()
        {
            SetStyle(ControlStyles.Selectable, true);
            TabStop = true;
            Format = "0.###";
            Cursor = Cursors.Hand;
            AccessibleRole = AccessibleRole.Slider;
        }

        public double[] Steps { get { return steps; } set { steps = value; Invalidate(); } }

        public double Value
        {
            get { return value; }
            set { this.value = value; Invalidate(); }
        }

        int Index
        {
            get
            {
                int best = 0;
                for (int i = 1; i < steps.Length; i++) if (Math.Abs(steps[i] - value) < Math.Abs(steps[best] - value)) best = i;
                return best;
            }
        }

        void Pick(int index)
        {
            index = Math.Clamp(index, 0, steps.Length - 1);
            if (steps[index] == value) return;
            value = steps[index];
            Invalidate();
            if (ValueChanged != null) ValueChanged(this, EventArgs.Empty);
        }

        void Track(int x) { Pick((int)Math.Round((double)(x - Px(8)) / Math.Max(1, Width - Px(16)) * (steps.Length - 1))); }

        protected override void OnMouseDown(MouseEventArgs e) { Focus(); Track(e.X); base.OnMouseDown(e); }
        protected override void OnMouseMove(MouseEventArgs e) { if (e.Button == MouseButtons.Left) Track(e.X); base.OnMouseMove(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        protected override bool IsInputKey(Keys k) { return k == Keys.Left || k == Keys.Right || base.IsInputKey(k); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Left) Pick(Index - 1);
            if (e.KeyCode == Keys.Right) Pick(Index + 1);
            base.OnKeyDown(e);
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Parent == null ? Theme.Surface : Parent.BackColor);
            var top = new RectangleF(0, 0, Width, Px(18));
            Theme.Write(g, Caption, Theme.Small, Theme.Text2, top, StringAlignment.Near, StringAlignment.Center);
            Theme.Write(g, value.ToString(Format, CultureInfo.CurrentCulture), Theme.Mono, Theme.Text, top, StringAlignment.Far, StringAlignment.Center);
            if (steps == null) return;
            float y = Px(28), left = Px(8), span = Width - Px(16), x = left + span * Index / Math.Max(1, steps.Length - 1);
            using (var p = new Pen(Theme.Surface3, Px(4)) { StartCap = LineCap.Round, EndCap = LineCap.Round }) g.DrawLine(p, left, y, left + span, y);
            using (var p = new Pen(Theme.Red, Px(4)) { StartCap = LineCap.Round, EndCap = LineCap.Round }) g.DrawLine(p, left, y, x, y);
            using (var b = new SolidBrush(Focused ? Theme.Amber : Theme.Text)) g.FillEllipse(b, x - Px(6), y - Px(6), Px(12), Px(12));
        }
    }

    /// <summary>One slider per weight of the selected neuron. Double-click a number to type it.</summary>
    public sealed class WeightList : Canvas
    {
        const double Limit = 10;
        string[] names = new string[0];
        float[] weights = new float[0];
        int offset, dragging = -1, selected = -1;
        TextBox editor;

        public event Action<int, float> WeightChanged;
        public event Action<int> WeightSelected;

        protected override bool SpotOutside { get { return true; } }

        public WeightList() { SetStyle(ControlStyles.Selectable, true); TabStop = true; AccessibleName = "Weights of the selected neuron"; }

        int RowHeight { get { return Px(26); } }
        int Shown { get { return Math.Max(1, Height / RowHeight); } }
        public bool IsBusy { get { return dragging >= 0 || editor != null; } }

        public int Selected
        {
            get { return selected; }
            set
            {
                selected = value;
                if (value >= 0 && (value < offset || value >= offset + Shown)) Scroll(value - Shown / 2);
                Invalidate();
            }
        }

        public void SetWeights(string[] rowNames, float[] values)
        {
            if (rowNames.Length != names.Length) { offset = 0; selected = -1; CloseEditor(false); }
            names = rowNames;
            weights = values;
            Invalidate();
        }

        void Scroll(int to) { offset = Math.Clamp(to, 0, Math.Max(0, names.Length - Shown)); Invalidate(); }

        RectangleF Bar(int row) { return new RectangleF(Px(100), row * RowHeight, Width - Px(100) - Px(66), RowHeight); }

        void Change(int index, double v)
        {
            v = Math.Clamp(v, -Limit, Limit);
            weights[index] = (float)v;
            Invalidate();
            if (WeightChanged != null) WeightChanged(index, (float)v);
        }

        // The middle of the bar is fine-grained and the ends are coarse.
        static double ToValue(double t) { return Math.Sign(t) * t * t * Limit; }
        static double ToPlace(double v) { return Math.Sign(v) * Math.Sqrt(Math.Min(1, Math.Abs(v) / Limit)); }

        void Drag(int x)
        {
            var bar = Bar(0);
            Change(dragging, ToValue(Math.Clamp((x - bar.X - bar.Width / 2) / (bar.Width / 2), -1, 1)));
        }

        protected override bool IsInputKey(Keys k) { return (k >= Keys.Left && k <= Keys.Down) || base.IsInputKey(k); }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (names.Length > 0)
            {
                if (e.KeyCode == Keys.Down) Choose(Math.Min(names.Length - 1, selected + 1));
                if (e.KeyCode == Keys.Up) Choose(Math.Max(0, selected - 1));
                if (selected >= 0 && e.KeyCode == Keys.Left) Change(selected, weights[selected] - 0.05);
                if (selected >= 0 && e.KeyCode == Keys.Right) Change(selected, weights[selected] + 0.05);
                if (selected >= 0 && e.KeyCode == Keys.Enter) OpenEditor(selected);
            }
            base.OnKeyDown(e);
        }

        void Choose(int index)
        {
            Selected = index;
            if (WeightSelected != null) WeightSelected(index);
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            CloseEditor(true);
            Focus();
            int row = offset + e.Y / RowHeight;
            if (row >= 0 && row < names.Length)
            {
                Choose(row);
                var bar = Bar(0);
                if (e.Clicks == 2 && e.X > bar.Right) OpenEditor(row);
                else if (e.X >= bar.X && e.X <= bar.Right) { dragging = row; Drag(e.X); }
            }
            base.OnMouseDown(e);
        }

        protected override void OnMouseMove(MouseEventArgs e) { if (dragging >= 0) Drag(e.X); base.OnMouseMove(e); }
        protected override void OnMouseUp(MouseEventArgs e) { dragging = -1; base.OnMouseUp(e); }
        protected override void OnMouseWheel(MouseEventArgs e) { CloseEditor(true); Scroll(offset - Math.Sign(e.Delta) * 2); base.OnMouseWheel(e); }

        void OpenEditor(int index)
        {
            var bar = Bar(index - offset);
            editor = new TextBox
            {
                Text = weights[index].ToString("0.0000", CultureInfo.CurrentCulture),
                Tag = index,
                Font = Theme.Mono,
                BackColor = Theme.Surface3,
                ForeColor = Theme.Text,
                BorderStyle = BorderStyle.FixedSingle,
                Bounds = new Rectangle((int)bar.Right + Px(2), (int)bar.Y + Px(2), Px(62), RowHeight - Px(4))
            };
            editor.KeyDown += (s, e) =>
            {
                if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Escape)
                {
                    e.Handled = e.SuppressKeyPress = true;
                    CloseEditor(e.KeyCode == Keys.Enter);
                }
            };
            editor.LostFocus += (s, e) => CloseEditor(true);
            Controls.Add(editor);
            editor.SelectAll();
            editor.Focus();
        }

        void CloseEditor(bool keep)
        {
            var box = editor;
            if (box == null) return;
            editor = null;
            double v;
            if (keep && double.TryParse(box.Text, NumberStyles.Float, CultureInfo.CurrentCulture, out v) && double.IsFinite(v)) Change((int)box.Tag, v);
            Controls.Remove(box);
            box.Dispose();
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Parent == null ? Theme.Surface : Parent.BackColor);
            for (int row = 0; row < Shown + 1 && offset + row < names.Length; row++)
            {
                int i = offset + row;
                var bar = Bar(row);
                if (i == selected) using (var b = new SolidBrush(Theme.Surface3)) g.FillRectangle(b, 0, bar.Y, Width, RowHeight);
                Theme.WriteName(g, names[i], i == selected ? Theme.Text : Theme.Text2, new RectangleF(Px(2), bar.Y, Px(96), RowHeight), StringAlignment.Near);
                float mid = bar.X + bar.Width / 2, y = bar.Y + RowHeight / 2f, x = mid + (float)(ToPlace(weights[i]) * bar.Width / 2);
                using (var p = new Pen(Theme.LineStrong, Px(2))) g.DrawLine(p, bar.X, y, bar.Right, y);
                using (var p = new Pen(weights[i] >= 0 ? Theme.Red : Theme.Blue, Px(4))) g.DrawLine(p, mid, y, x, y);
                using (var b = new SolidBrush(Theme.Text)) g.FillEllipse(b, x - Px(5), y - Px(5), Px(10), Px(10));
                Theme.Write(g, weights[i].ToString(Math.Abs(weights[i]) < 10 ? "0.000" : "0.0", CultureInfo.CurrentCulture), Theme.Mono, Theme.Text, new RectangleF(bar.Right, bar.Y, Width - bar.Right - Px(8), RowHeight), StringAlignment.Far, StringAlignment.Center);
            }
            if (names.Length > Shown)
            {
                float h = Math.Max(Px(16), (float)Height * Shown / names.Length), y = (Height - h) * offset / Math.Max(1, names.Length - Shown);
                using (var b = new SolidBrush(Theme.LineStrong)) g.FillRectangle(b, Width - Px(4), y, Px(3), h);
            }
        }
    }

    /// <summary>Text in a card with a red edge. Used for explanations.</summary>
    public sealed class NoteCard : Canvas
    {
        string note = "";
        Color edge = Theme.Red;
        public string Note { get { return note; } set { note = Theme.Signs(value); AccessibleName = note; Invalidate(); } }
        public Color Edge { get { return edge; } set { edge = value; Invalidate(); } }
        public string Heading { get; set; }
        public Font TextFont { get; set; }
        public NoteCard() { TextFont = Theme.Small; }

        /// <summary>How tall the card has to be for its words, so the tests can check that they fit.</summary>
        public float ContentHeight(Graphics g)
        {
            float y = Px(8) + (string.IsNullOrEmpty(Heading) ? 0 : Px(22));
            foreach (string line in note.Split('\n')) y += g.MeasureString(line.Length == 0 ? "x" : line, TextFont, Width - Px(20)).Height;
            return y;
        }

        protected override void Draw(Graphics g)
        {
            g.Clear(Parent == null ? Theme.Surface : Parent.BackColor);
            using (var path = Theme.Round(new RectangleF(0, 0, Width - 1, Height - 1), Px(6)))
            using (var b = new SolidBrush(Theme.Surface2)) g.FillPath(b, path);
            using (var b = new SolidBrush(edge)) g.FillRectangle(b, 0, Px(6), Px(3), Height - Px(12));
            float y = Px(8);
            if (!string.IsNullOrEmpty(Heading))
            {
                Theme.Write(g, Heading, Theme.Bold, Theme.Text, new RectangleF(Px(12), y, Width - Px(20), Px(20)), StringAlignment.Near, StringAlignment.Near);
                y += Px(22);
            }
            Theme.Write(g, note, TextFont, Theme.Text2, new RectangleF(Px(12), y, Width - Px(20), Height - y - Px(4)), StringAlignment.Near, StringAlignment.Near);
        }
    }

    /// <summary>The bar across the top with the name and a small neuron mark.</summary>
    public sealed class Header : Canvas
    {
        public Header() { BackColor = Theme.Back; }

        protected override void Draw(Graphics g)
        {
            g.Clear(Theme.Back);
            float cy = Height / 2f;
            PointF[] a = { new PointF(Px(22), cy - Px(10)), new PointF(Px(22), cy + Px(10)) }, c = { new PointF(Px(48), cy) };
            using (var p = new Pen(Theme.Red, Px(2))) foreach (var q in a) g.DrawLine(p, q, c[0]);
            Theme.Glow(g, c[0].X, c[0].Y, Px(16), Theme.RedText, 150);
            using (var b = new SolidBrush(Theme.Text2)) foreach (var q in a) g.FillEllipse(b, q.X - Px(4), q.Y - Px(4), Px(8), Px(8));
            using (var b = new SolidBrush(Theme.RedText)) g.FillEllipse(b, c[0].X - Px(6), c[0].Y - Px(6), Px(12), Px(12));
            using (var b = new SolidBrush(Theme.Text)) g.DrawString("PSNEURON", Theme.Title, b, Px(64), cy - Theme.Title.Height / 2f);
            using (var p = new Pen(Theme.Line)) g.DrawLine(p, 0, Height - 1, Width, Height - 1);
        }
    }
}
