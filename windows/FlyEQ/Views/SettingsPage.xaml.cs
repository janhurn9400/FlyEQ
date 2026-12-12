using System.Collections.ObjectModel;
using FlyEQ.Model;
using FlyEQ.Race;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;

namespace FlyEQ.Views;

public sealed partial class SettingsPage : Page
{
    private readonly ObservableCollection<string> _log = [];
    private bool _updating;

    public SettingsPage()
    {
        InitializeComponent();
        LogList.ItemsSource = _log;
        VersionText.Text = $"FlyEQ {typeof(App).Assembly.GetName().Version?.ToString(3)} for Windows";
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        App.Model.Changed += Refresh;
        App.Model.LogAppended += OnLog;
        _log.Clear();
        foreach (var entry in App.Model.Session.Log.TakeLast(200)) _log.Insert(0, Line(entry));
        _updating = true;
        ConnectionChoice.SelectedIndex = (int)App.Model.RunMode;
        BridgeBox.Text = App.Model.RunBridge;
        _updating = false;
        Refresh();
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e)
    {
        App.Model.Changed -= Refresh;
        App.Model.LogAppended -= OnLog;
    }

    private static string Line(LogEntry e) =>
        $"{e.Time:HH:mm:ss.fff} {e.Direction,-4} {e.Text}" + (e.Bytes.Length > 0 ? $"\n{e.Bytes.Hex()}" : "");

    private void OnLog(LogEntry e)
    {
        _log.Insert(0, Line(e));
        while (_log.Count > 200) _log.RemoveAt(_log.Count - 1);
    }

    private void Refresh()
    {
        var m = App.Model;
        var s = m.State;
        BridgePanel.Visibility = ConnectionChoice.SelectedIndex == (int)ConnectionMode.Bridge ? Visibility.Visible : Visibility.Collapsed;
        ConnectionStatus.Text = m.ConnectionText;
        var lines = new List<string>();
        if (s.Chip is { } c) lines.Add($"Chip: {c.Name}" + (c.IsVerified ? "" : " (not verified)"));
        if (s.Chip?.Firmware is { } fw) lines.Add($"Firmware: {fw}");
        if (s.BuildInfo is { } bi && bi.Summary.Length > 0) lines.Add($"Build: {bi.Summary}");
        if (s.IsReady) lines.Add($"Access: {s.WriteAccess switch { WriteAccess.Verified => "verified", WriteAccess.Experimental => "experimental", _ => "read only" }}");
        DeviceInfo.Text = lines.Count > 0 ? string.Join("\n", lines) : "Not connected";
    }

    private void OnConnectionChanged(object sender, SelectionChangedEventArgs e)
    {
        Refresh();
        if (_updating) return;
        var mode = (ConnectionMode)ConnectionChoice.SelectedIndex;
        // The bridge needs an address first; Bluetooth and demo switch right away.
        if (mode != ConnectionMode.Bridge) App.Model.Reconnect(mode, BridgeBox.Text);
    }

    private void OnApply(object sender, RoutedEventArgs e) =>
        App.Model.Reconnect(ConnectionMode.Bridge, string.IsNullOrWhiteSpace(BridgeBox.Text) ? "10.211.55.2" : BridgeBox.Text.Trim());
}
