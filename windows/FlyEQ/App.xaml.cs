using FlyEQ.Model;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;

namespace FlyEQ;

public partial class App : Application
{
    public static AppModel Model { get; private set; } = null!;
    public static MainWindow? Main { get; private set; }
    private Tray? _tray;

    public App()
    {
        InitializeComponent();
        UnhandledException += (_, e) => e.Handled = true;
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        var argv = Environment.GetCommandLineArgs();
        Model = new AppModel(DispatcherQueue.GetForCurrentThread(), argv);
        _tray = new Tray();
        Main = new MainWindow();
        // -tray: start in the notification area only (e.g. at sign-in).
        if (!argv.Contains("-tray")) Main.Activate();
        DebugStart(argv);
    }

    /// <summary>Launch arguments for screenshots and testing: -page equalizer|settings, -editor (first custom EQ),
    /// -flyout (the notification area flyout).</summary>
    private void DebugStart(string[] argv)
    {
        var i = Array.IndexOf(argv, "-page");
        if (i >= 0 && i + 1 < argv.Length) Main!.NavigateTo(argv[i + 1]);
        if (argv.Contains("-editor"))
        {
            Main!.NavigateTo("equalizer");
            var id = (Model.CustomEQs.FirstOrDefault() ?? Model.NewEQ()).Id;
            Main.DispatcherQueue.TryEnqueue(DispatcherQueuePriority.Low, () => (Main.CurrentPage as Views.EqualizerPage)?.Edit(id));
        }
        if (argv.Contains("-flyout")) Main!.DispatcherQueue.TryEnqueue(DispatcherQueuePriority.Low, () => _tray?.ShowFlyout());
    }

    /// <summary>Brings the main window to the front, optionally on a page.</summary>
    public static void ShowMain(string? page = null)
    {
        Main ??= new MainWindow();
        if (page != null) Main.NavigateTo(page);
        Main.ShowAndFocus();
    }

    public static void Quit()
    {
        Main?.AllowClose();
        Main?.Close();
        (Current as App)?._tray?.Dispose();
        Current.Exit();
    }
}
