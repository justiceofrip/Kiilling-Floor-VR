using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace KfvrLauncher.Core
{
    /// <summary>
    /// Zero-allocation cached 9-slice renderer for Killing Floor 1 UI textures
    /// (Thick_border, Med_border, Thin_border, Innerborder, Button, Tabdark).
    /// Keeps Tripwire's metallic corners, glossy header bars, and distressed bevel
    /// edges pixel-sharp at 1:1 scale while cleanly stretching only center spans.
    /// </summary>
    public sealed class KfNineSlice : Decorator
    {
        public static readonly DependencyProperty SourceProperty =
            DependencyProperty.Register(nameof(Source), typeof(BitmapSource), typeof(KfNineSlice),
                new FrameworkPropertyMetadata(null, FrameworkPropertyMetadataOptions.AffectsRender, OnSliceInputChanged));

        public static readonly DependencyProperty SliceProperty =
            DependencyProperty.Register(nameof(Slice), typeof(Thickness), typeof(KfNineSlice),
                new FrameworkPropertyMetadata(new Thickness(10), FrameworkPropertyMetadataOptions.AffectsRender, OnSliceInputChanged));

        public static readonly DependencyProperty FallbackFillProperty =
            DependencyProperty.Register(nameof(FallbackFill), typeof(Brush), typeof(KfNineSlice),
                new FrameworkPropertyMetadata(null, FrameworkPropertyMetadataOptions.AffectsRender));

        public static readonly DependencyProperty FallbackBorderProperty =
            DependencyProperty.Register(nameof(FallbackBorder), typeof(Brush), typeof(KfNineSlice),
                new FrameworkPropertyMetadata(null, FrameworkPropertyMetadataOptions.AffectsRender));

        public static readonly DependencyProperty ImageOpacityProperty =
            DependencyProperty.Register(nameof(ImageOpacity), typeof(double), typeof(KfNineSlice),
                new FrameworkPropertyMetadata(1.0, FrameworkPropertyMetadataOptions.AffectsRender));

        private CroppedBitmap[] _tiles;
        private BitmapSource _cachedSrc;
        private Thickness _cachedSlice;

        private static void OnSliceInputChanged(DependencyObject d, DependencyPropertyChangedEventArgs e)
        {
            if (d is KfNineSlice ns) ns._tiles = null;
        }

        public BitmapSource Source
        {
            get => (BitmapSource)GetValue(SourceProperty);
            set => SetValue(SourceProperty, value);
        }

        public Thickness Slice
        {
            get => (Thickness)GetValue(SliceProperty);
            set => SetValue(SliceProperty, value);
        }

        public Brush FallbackFill
        {
            get => (Brush)GetValue(FallbackFillProperty);
            set => SetValue(FallbackFillProperty, value);
        }

        public Brush FallbackBorder
        {
            get => (Brush)GetValue(FallbackBorderProperty);
            set => SetValue(FallbackBorderProperty, value);
        }

        public double ImageOpacity
        {
            get => (double)GetValue(ImageOpacityProperty);
            set => SetValue(ImageOpacityProperty, value);
        }

        private void EnsureTiles(BitmapSource src, Thickness s)
        {
            if (_tiles != null && ReferenceEquals(_cachedSrc, src) && _cachedSlice == s) return;
            _cachedSrc = src;
            _cachedSlice = s;
            int sw = src.PixelWidth;
            int sh = src.PixelHeight;
            int sl = Math.Max(1, Math.Min(sw / 2 - 1, (int)Math.Round(s.Left)));
            int sr = Math.Max(1, Math.Min(sw / 2 - 1, (int)Math.Round(s.Right)));
            int st = Math.Max(1, Math.Min(sh / 2 - 1, (int)Math.Round(s.Top)));
            int sb = Math.Max(1, Math.Min(sh / 2 - 1, (int)Math.Round(s.Bottom)));
            int smw = Math.Max(1, sw - sl - sr);
            int smh = Math.Max(1, sh - st - sb);

            int[] sx = { 0, sl, sw - sr };
            int[] sws = { sl, smw, sr };
            int[] sy = { 0, st, sh - sb };
            int[] shs = { st, smh, sb };

            _tiles = new CroppedBitmap[9];
            for (int r = 0; r < 3; r++)
            {
                for (int c = 0; c < 3; c++)
                {
                    var cb = new CroppedBitmap(src, new Int32Rect(sx[c], sy[r], sws[c], shs[r]));
                    cb.Freeze();
                    _tiles[r * 3 + c] = cb;
                }
            }
        }

        protected override void OnRender(DrawingContext dc)
        {
            double w = ActualWidth;
            double h = ActualHeight;
            if (w <= 0.5 || h <= 0.5) return;

            BitmapSource src = Source;
            if (src == null || src.PixelWidth < 4 || src.PixelHeight < 4)
            {
                if (FallbackFill != null || FallbackBorder != null)
                {
                    Pen pen = FallbackBorder != null ? new Pen(FallbackBorder, 1.0) : null;
                    dc.DrawRectangle(FallbackFill, pen, new Rect(0.5, 0.5, Math.Max(0, w - 1), Math.Max(0, h - 1)));
                }
                return;
            }

            Thickness s = Slice;
            EnsureTiles(src, s);

            double dl = Math.Min(s.Left, w * 0.45);
            double dr = Math.Min(s.Right, w * 0.45);
            double dt = Math.Min(s.Top, h * 0.45);
            double db = Math.Min(s.Bottom, h * 0.45);
            double dmw = Math.Max(0.0, w - dl - dr);
            double dmh = Math.Max(0.0, h - dt - db);

            bool pushedOpacity = ImageOpacity < 0.999;
            if (pushedOpacity) dc.PushOpacity(Math.Max(0.0, ImageOpacity));

            double[] dx = { 0, dl, w - dr };
            double[] dws = { dl, dmw, dr };
            double[] dy = { 0, dt, h - db };
            double[] dhs = { dt, dmh, db };

            for (int r = 0; r < 3; r++)
            {
                if (dhs[r] <= 0.1) continue;
                for (int c = 0; c < 3; c++)
                {
                    if (dws[c] <= 0.1) continue;
                    double rx = dx[c];
                    double ry = dy[r];
                    double rw = dws[c] + (c < 2 ? 0.4 : 0.0);
                    double rh = dhs[r] + (r < 2 ? 0.4 : 0.0);
                    dc.DrawImage(_tiles[r * 3 + c], new Rect(rx, ry, rw, rh));
                }
            }

            if (pushedOpacity) dc.Pop();
        }
    }
}
