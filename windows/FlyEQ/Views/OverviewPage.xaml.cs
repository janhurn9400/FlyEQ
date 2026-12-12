using FlyEQ.Race;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;

namespace FlyEQ.Views;

public sealed partial class OverviewPage : Page
{
    private readonly BatteryCard _left = new("Left"), _right = new("Right"), _case = new("Case");
    private bool _updating;
    private NoiseControl? _sending;

    public OverviewPage()
    {
        InitializeComponent();
        Grid.SetColumn(_right, 1);
        Grid.SetColumn(_case, 2);
        BatteryGrid.Children.Add(_left);
        BatteryGrid.Children.Add(_right);
        BatteryGrid.Children.Add(_case);
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        App.Model.Changed += Refresh;
        Refresh();
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e) => App.Model.Changed -= Refresh;

    private void Refresh()
    {
        var m = App.Model;
        var s = m.State;
        DeviceTitle.Text = m.DeviceName ?? "Earbuds";
        StatusText.Text = m.ConnectionText;
        Busy.IsActive = !s.IsReady || (s.Settings == null && !s.IsSilent);
        Busy.Visibility = Busy.IsActive ? Visibility.Visible : Visibility.Collapsed;

        var notice = s.IsSilent
            ? "The earbuds don’t answer. Is FlyEQ or Flycc open on another device, such as your phone? Close it there, and FlyEQ picks the earbuds up by itself."
            : m.AccessNotice;
        Notice.Message = notice ?? "";
        Notice.IsOpen = notice != null;
        ErrorBar.Message = m.Error ?? "";
        ErrorBar.IsOpen = m.Error != null;

        var b = s.IsReady ? s.Battery : null;
        _left.Set(b?.Left, null);
        _right.Set(b?.Right, null);
        _case.Set(b?.Case, b == null ? null : b.LidOpen ? "Lid open" : "Lid closed");

        _updating = true;
        var noise = _sending ?? s.NoiseControl;
        NoiseBar.SelectedItem = noise == null ? null : NoiseBar.Items.FirstOrDefault(i => (string)i.Tag == noise.ToString());
        NoiseBar.IsEnabled = m.CanWrite && s.NoiseControl != null;
        _updating = false;
        NoiseDetail.Text = noise switch
        {
            NoiseControl.Anc => "Blocks out the world around you.",
            NoiseControl.Transparency => "Lets the world around you in.",
            NoiseControl.Adaptive => "Adjusts to the noise around you.",
            NoiseControl.Off => "No noise control.",
            _ => "",
        };

        EQText.Text = m.ActiveCustomId is { } id && m.Find(id) is { } eq ? $"{eq.Name} (custom)"
            : s.EqPreset is { } p ? p.DisplayName()
            : s.EqSelection is { } g && g > 5 ? $"Custom {g - 5} (saved on the earbuds)" : "—";
    }

    private async void OnNoiseChanged(SelectorBar sender, SelectorBarSelectionChangedEventArgs args)
    {
        if (_updating || sender.SelectedItem?.Tag is not string tag || !Enum.TryParse<NoiseControl>(tag, out var n)) return;
        if (n == App.Model.State.NoiseControl) return;
        _sending = n;
        await App.Model.SetNoise(n);
        _sending = null;
        Refresh();
    }

    private void OnErrorClosed(InfoBar sender, InfoBarClosedEventArgs args) => App.Model.ClearError();

    private void OnEQClick(object sender, RoutedEventArgs e) => App.Main?.NavigateTo("equalizer");
}
