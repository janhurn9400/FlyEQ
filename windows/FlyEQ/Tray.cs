// The notification area icon: the Windows counterpart of the Mac menu bar item. Left click opens the flyout
// (battery, noise control, EQ), right click the system context menu. H.NotifyIcon wraps Shell_NotifyIcon.

using System.Windows.Input;
using H.NotifyIcon;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media.Imaging;

namespace FlyEQ;

public sealed class Tray : IDisposable
{
    private readonly TaskbarIcon _icon;
    private TrayFlyout? _flyout;

    public Tray()
    {
        var menu = new MenuFlyout();
        menu.Items.Add(Item("Open FlyEQ", () => App.ShowMain()));
        menu.Items.Add(Item("Equalizer", () => App.ShowMain("equalizer")));
        menu.Items.Add(Item("Settings", () => App.ShowMain("settings")));
        menu.Items.Add(new MenuFlyoutSeparator());
        menu.Items.Add(Item("Quit FlyEQ", App.Quit));

        _icon = new TaskbarIcon
        {
            ToolTipText = "FlyEQ",
            IconSource = new BitmapImage(new Uri(Path.Combine(AppContext.BaseDirectory, "Assets", "FlyEQ.ico"))),
            ContextMenuMode = ContextMenuMode.SecondWindow,
            ContextFlyout = menu,
            NoLeftClickDelay = true,
            LeftClickCommand = new Command(ToggleFlyout),
        };
        _icon.ForceCreate(enablesEfficiencyMode: false);
        App.Model.Changed += UpdateTooltip;
        UpdateTooltip();
    }

    private static MenuFlyoutItem Item(string text, Action action)
    {
        var i = new MenuFlyoutItem { Text = text };
        i.Click += (_, _) => action();
        return i;
    }

    public void ShowFlyout()
    {
        _flyout ??= new TrayFlyout();
        _flyout.Show();
    }

    private void ToggleFlyout()
    {
        _flyout ??= new TrayFlyout();
        _flyout.Toggle();
    }

    private void UpdateTooltip()
    {
        var s = App.Model.State;
        var b = s.IsReady ? s.Battery : null;
        _icon.ToolTipText = b == null ? $"FlyEQ – {App.Model.ConnectionText}" : $"FlyEQ – L {b.Left.Percent} %, R {b.Right.Percent} %, Case {b.Case.Percent} %";
    }

    public void Dispose()
    {
        App.Model.Changed -= UpdateTooltip;
        _icon.Dispose();
        _flyout?.Close();
    }

    private sealed class Command(Action run) : ICommand
    {
        public event EventHandler? CanExecuteChanged { add { } remove { } }
        public bool CanExecute(object? parameter) => true;
        public void Execute(object? parameter) => run();
    }
}
