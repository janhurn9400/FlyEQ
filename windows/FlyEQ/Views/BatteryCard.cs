// One battery level (left, right or case) as a card: system battery glyph, percent, a progress bar that animates
// its own value changes, and "Charging" with the bolt while it charges.

using FlyEQ.Race;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace FlyEQ.Views;

public sealed partial class BatteryCard : UserControl
{
    private readonly TextBlock _title = new() { Style = Res<Style>("BodyTextBlockStyle") };
    private readonly TextBlock _percent = new() { Style = Res<Style>("SubtitleTextBlockStyle") };
    private readonly TextBlock _detail = new() { Style = Res<Style>("CaptionTextBlockStyle"), Foreground = Res<Brush>("TextFillColorSecondaryBrush") };
    private readonly FontIcon _glyph = new() { FontSize = 22 };
    private readonly ProgressBar _bar = new() { Maximum = 100, Margin = new Thickness(0, 10, 0, 0) };

    private static T Res<T>(string key) => (T)Application.Current.Resources[key];

    public BatteryCard(string title)
    {
        var card = new Border { Style = Res<Style>("CardStyle") };
        Content = card;
        _title.Text = title;
        var top = new Grid { ColumnSpacing = 12 };
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        top.ColumnDefinitions.Add(new ColumnDefinition());
        var text = new StackPanel { Children = { _title, _percent, _detail } };
        Grid.SetColumn(text, 1);
        _glyph.VerticalAlignment = VerticalAlignment.Top;
        _glyph.Margin = new Thickness(0, 4, 0, 0);
        top.Children.Add(_glyph);
        top.Children.Add(text);
        card.Child = new StackPanel { Children = { top, _bar } };
        Set(null, null);
    }

    public void Set(Level? level, string? extra)
    {
        if (level == null)
        {
            _percent.Text = "—";
            _detail.Text = extra ?? "Not connected";
            _bar.Value = 0;
            _bar.Opacity = 0.4;
            _glyph.Glyph = ""; // battery unknown
            return;
        }
        _bar.Opacity = 1;
        _percent.Text = $"{level.Percent} %";
        _bar.Value = level.Percent;
        var step = Math.Clamp(level.Percent / 10, 0, 10);
        // Segoe Fluent Icons: Battery0…9 E850…E859, Battery10 E83F; BatteryCharging0…8 E85A…E862, 9 E83E, 10 EA93.
        _glyph.Glyph = level.Charging
            ? step switch { 10 => "", 9 => "", _ => char.ConvertFromUtf32(0xE85A + step) }
            : step == 10 ? "" : char.ConvertFromUtf32(0xE850 + step);
        _bar.Foreground = level.Percent <= 15 && !level.Charging ? Res<Brush>("SystemFillColorCriticalBrush") : Res<Brush>("AccentFillColorDefaultBrush");
        _detail.Text = string.Join(" · ", new[] { level.Charging ? "Charging" : null, extra }.Where(x => x != null));
    }
}
