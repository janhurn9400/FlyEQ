// The flyout above the notification area icon, like the Mac menu bar panel: battery, noise control and EQ at a
// glance. A borderless, always-on-top acrylic window that closes when it loses focus.

using FlyEQ.Race;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Windows.Graphics;

namespace FlyEQ;

public sealed partial class TrayFlyout : Window
{
    private const int Width = 360, Height = 345;
    private readonly List<(TextBlock Label, TextBlock Value)> _battery = [];
    private bool _updating;
    private DateTime _hiddenAt;
    private List<object> _eqChoices = [];

    public TrayFlyout()
    {
        InitializeComponent();
        var p = OverlappedPresenter.CreateForContextMenu();
        AppWindow.SetPresenter(p);
        AppWindow.IsShownInSwitchers = false;
        foreach (var (name, col) in new[] { ("Left", 0), ("Right", 1), ("Case", 2) })
        {
            var label = new TextBlock { Text = name, Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"],
                Foreground = (Microsoft.UI.Xaml.Media.Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] };
            var value = new TextBlock { Style = (Style)Application.Current.Resources["SubtitleTextBlockStyle"] };
            var card = new Border { Style = (Style)Application.Current.Resources["CardStyle"], Padding = new Thickness(12, 8, 12, 8),
                Child = new StackPanel { Children = { label, value } } };
            Grid.SetColumn(card, col);
            BatteryRow.Children.Add(card);
            _battery.Add((label, value));
        }
        Activated += (_, e) =>
        {
            if (e.WindowActivationState == WindowActivationState.Deactivated) Hide();
        };
        App.Model.Changed += Refresh;
    }

    public void Toggle()
    {
        if (AppWindow.IsVisible) { Hide(); return; }
        // A click on the icon while the flyout is open first deactivates it; don't reopen right away.
        if ((DateTime.UtcNow - _hiddenAt).TotalMilliseconds < 300) return;
        Show();
    }

    public void Show()
    {
        Refresh();
        var hwnd = WinRT.Interop.WindowNative.GetWindowHandle(this);
        var scale = Native.GetDpiForWindow(hwnd) / 96.0;
        Native.GetCursorPos(out var cursor);
        var area = DisplayArea.GetFromPoint(new PointInt32(cursor.X, cursor.Y), DisplayAreaFallback.Nearest).WorkArea;
        int w = (int)(Width * scale), h = (int)(Height * scale), gap = (int)(12 * scale);
        var x = Math.Clamp(cursor.X - w / 2, area.X + gap, area.X + area.Width - w - gap);
        var y = area.Y + area.Height - h - gap;
        AppWindow.MoveAndResize(new RectInt32(x, y, w, h));
        AppWindow.Show();
        Activate();
        Native.SetForegroundWindow(hwnd);
    }

    private void Hide()
    {
        _hiddenAt = DateTime.UtcNow;
        AppWindow.Hide();
    }

    private void Refresh()
    {
        var m = App.Model;
        var s = m.State;
        Title.Text = m.DeviceName ?? "FlyEQ";
        Status.Text = m.ConnectionText;
        var b = s.IsReady ? s.Battery : null;
        Level?[] levels = [b?.Left, b?.Right, b?.Case];
        for (var i = 0; i < 3; i++)
        {
            var value = _battery[i].Value;
            value.Inlines.Clear();
            value.Inlines.Add(new Microsoft.UI.Xaml.Documents.Run { Text = levels[i] is { } l ? $"{l.Percent} %" : "—" });
            if (levels[i]?.Charging == true)
                value.Inlines.Add(new Microsoft.UI.Xaml.Documents.Run { Text = " \uE945", FontSize = 14, FontFamily = new Microsoft.UI.Xaml.Media.FontFamily("Segoe Fluent Icons") });
        }

        _updating = true;
        NoiseBar.SelectedItem = s.NoiseControl is { } n ? NoiseBar.Items.FirstOrDefault(i => (string)i.Tag == n.ToString()) : null;
        NoiseBar.IsEnabled = m.CanWrite && s.NoiseControl != null;

        var choices = new List<object>();
        choices.AddRange(m.Presets.Cast<object>());
        if (m.AllowsCustomEQ) choices.AddRange(m.CustomEQs);
        if (!choices.Select(Key).SequenceEqual(_eqChoices.Select(Key)))
        {
            _eqChoices = choices;
            EQBox.Items.Clear();
            foreach (var c in choices) EQBox.Items.Add(c is EQPreset p ? p.DisplayName() : ((CustomEQ)c).Name);
        }
        var active = m.ActiveCustomId is { } id ? _eqChoices.FindIndex(c => c is CustomEQ e && e.Id == id)
            : s.EqPreset is { } cur ? _eqChoices.FindIndex(c => c is EQPreset p && p == cur) : -1;
        EQBox.SelectedIndex = active;
        EQBox.IsEnabled = m.CanWrite;
        _updating = false;
    }

    private static string Key(object o) => o is CustomEQ e ? e.Id + e.Name : o.ToString()!;

    private async void OnNoiseChanged(SelectorBar sender, SelectorBarSelectionChangedEventArgs args)
    {
        if (_updating || sender.SelectedItem?.Tag is not string tag || !Enum.TryParse<NoiseControl>(tag, out var n)) return;
        if (n != App.Model.State.NoiseControl) await App.Model.SetNoise(n);
    }

    private async void OnEQChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_updating || EQBox.SelectedIndex < 0 || EQBox.SelectedIndex >= _eqChoices.Count) return;
        switch (_eqChoices[EQBox.SelectedIndex])
        {
            case EQPreset p: await App.Model.SetPreset(p); break;
            case CustomEQ c: App.Model.Play(c); break;
        }
    }

    private void OnOpen(object sender, RoutedEventArgs e)
    {
        Hide();
        App.ShowMain();
    }
}
