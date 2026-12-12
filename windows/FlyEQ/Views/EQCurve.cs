// The EQ curve: the only custom drawing in the app (WinUI has no control for it). The user's curve on a log
// frequency axis, 20 Hz … 20 kHz, ±12 dB, in the system accent colour with a soft fill. Redraws on size and band
// changes; the system's own animations move it (connected animation from the list into the editor).

using FlyEQ.Race;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.Foundation;
using Path = Microsoft.UI.Xaml.Shapes.Path;

namespace FlyEQ.Views;

public sealed partial class EQCurve : Grid
{
    private const double MinHz = 20, MaxHz = 20000, RangeDB = 12;
    private readonly Path _fill = new() { IsHitTestVisible = false };
    private readonly Path _line = new() { StrokeThickness = 2.5, StrokeLineJoin = PenLineJoin.Round, IsHitTestVisible = false };
    private readonly Path _grid = new() { StrokeThickness = 1, IsHitTestVisible = false };

    public static readonly DependencyProperty BandsProperty = DependencyProperty.Register(
        nameof(Bands), typeof(IReadOnlyList<PEQBand>), typeof(EQCurve), new PropertyMetadata(null, (d, _) => ((EQCurve)d).Redraw()));

    public static readonly DependencyProperty ShowGridProperty = DependencyProperty.Register(
        nameof(ShowGrid), typeof(bool), typeof(EQCurve), new PropertyMetadata(true, (d, _) => ((EQCurve)d).Redraw()));

    public IReadOnlyList<PEQBand>? Bands
    {
        get => (IReadOnlyList<PEQBand>?)GetValue(BandsProperty);
        set => SetValue(BandsProperty, value);
    }

    public bool ShowGrid
    {
        get => (bool)GetValue(ShowGridProperty);
        set => SetValue(ShowGridProperty, value);
    }

    public EQCurve()
    {
        Children.Add(_grid);
        Children.Add(_fill);
        Children.Add(_line);
        SizeChanged += (_, _) => Redraw();
        ActualThemeChanged += (_, _) => Redraw();
        Loaded += (_, _) => Redraw();
    }

    private Brush Res(string key) => (Brush)Application.Current.Resources[key];

    private void Redraw()
    {
        double w = ActualWidth, h = ActualHeight;
        if (w <= 0 || h <= 0) return;
        var accent = Res("AccentFillColorDefaultBrush");
        _line.Stroke = accent;
        var color = ((SolidColorBrush)accent).Color;
        _fill.Fill = new LinearGradientBrush
        {
            StartPoint = new Point(0, 0), EndPoint = new Point(0, 1),
            GradientStops =
            {
                new GradientStop { Color = Windows.UI.Color.FromArgb(90, color.R, color.G, color.B), Offset = 0 },
                new GradientStop { Color = Windows.UI.Color.FromArgb(10, color.R, color.G, color.B), Offset = 1 },
            },
        };
        _grid.Stroke = Res("DividerStrokeColorDefaultBrush");

        double X(double hz) => (Math.Log10(hz) - Math.Log10(MinHz)) / (Math.Log10(MaxHz) - Math.Log10(MinHz)) * w;
        double Y(double db) => h / 2 - Math.Clamp(db, -RangeDB, RangeDB) / RangeDB * (h / 2 - 3);

        var grid = new GeometryGroup();
        if (ShowGrid)
        {
            foreach (var hz in new[] { 100.0, 1000.0, 10000.0 })
                grid.Children.Add(new LineGeometry { StartPoint = new Point(X(hz), 0), EndPoint = new Point(X(hz), h) });
            foreach (var g in new[] { -6.0, 6.0 })
                grid.Children.Add(new LineGeometry { StartPoint = new Point(0, Y(g)), EndPoint = new Point(w, Y(g)) });
        }
        grid.Children.Add(new LineGeometry { StartPoint = new Point(0, Y(0)), EndPoint = new Point(w, Y(0)) });
        _grid.Data = grid;

        var n = Math.Max(48, (int)(w / 3));
        var freqs = Enumerable.Range(0, n).Select(i => MinHz * Math.Pow(MaxHz / MinHz, i / (double)(n - 1))).ToArray();
        var db = Bands is { Count: > 0 } b ? AirohaPEQ.ResponseDB(b, freqs) : new double[n];
        var line = new PolyLineSegment();
        for (var i = 1; i < n; i++) line.Points.Add(new Point(X(freqs[i]), Y(db[i])));
        var start = new Point(X(freqs[0]), Y(db[0]));
        _line.Data = new PathGeometry { Figures = { new PathFigure { StartPoint = start, Segments = { line } } } };

        var area = new PolyLineSegment();
        foreach (var p in line.Points) area.Points.Add(p);
        area.Points.Add(new Point(w, h));
        area.Points.Add(new Point(0, h));
        _fill.Data = new PathGeometry { Figures = { new PathFigure { StartPoint = start, IsClosed = true, Segments = { area } } } };
    }
}
