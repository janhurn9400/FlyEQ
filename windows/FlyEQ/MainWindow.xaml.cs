using FlyEQ.Views;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media.Animation;
using Microsoft.UI.Xaml.Navigation;
using Windows.Graphics;

namespace FlyEQ;

public sealed partial class MainWindow : Window
{
    private bool _allowClose;

    public MainWindow()
    {
        InitializeComponent();
        ExtendsContentIntoTitleBar = true;
        SetTitleBar(AppTitleBar);
        AppWindow.SetIcon(Path.Combine(AppContext.BaseDirectory, "Assets", "FlyEQ.ico"));
        AppWindow.TitleBar.PreferredHeightOption = TitleBarHeightOption.Tall;
        var scale = (Content as FrameworkElement)?.XamlRoot?.RasterizationScale ?? GetScale();
        AppWindow.Resize(new SizeInt32((int)(1040 * scale), (int)(760 * scale)));
        // Closing hides the window: FlyEQ stays in the notification area (Quit there ends it).
        AppWindow.Closing += (_, e) =>
        {
            if (_allowClose) return;
            e.Cancel = true;
            AppWindow.Hide();
        };
        Nav.SelectedItem = Nav.MenuItems[0];
    }

    private double GetScale()
    {
        var hwnd = WinRT.Interop.WindowNative.GetWindowHandle(this);
        return Native.GetDpiForWindow(hwnd) / 96.0;
    }

    public void AllowClose() => _allowClose = true;

    public void ShowAndFocus()
    {
        AppWindow.Show();
        if (AppWindow.Presenter is OverlappedPresenter { State: OverlappedPresenterState.Minimized } p) p.Restore();
        Activate();
    }

    public object? CurrentPage => ContentFrame.Content;

    public void NavigateTo(string tag)
    {
        if (tag == "settings") Nav.SelectedItem = Nav.SettingsItem;
        else Nav.SelectedItem = Nav.MenuItems.OfType<NavigationViewItem>().FirstOrDefault(i => (string)i.Tag == tag);
    }

    private void OnNavSelectionChanged(NavigationView sender, NavigationViewSelectionChangedEventArgs args)
    {
        var page = args.IsSettingsSelected ? typeof(SettingsPage)
            : (args.SelectedItem as NavigationViewItem)?.Tag switch { "equalizer" => typeof(EqualizerPage), _ => typeof(OverviewPage) };
        if (ContentFrame.CurrentSourcePageType == page) return;
        ContentFrame.Navigate(page, null, args.RecommendedNavigationTransitionInfo ?? new EntranceNavigationTransitionInfo());
        // Top-level pages do not stack: Back only leads out of the editor.
        ContentFrame.BackStack.Clear();
        AppTitleBar.IsBackButtonEnabled = false;
    }

    private void OnNavigated(object sender, NavigationEventArgs e) => AppTitleBar.IsBackButtonEnabled = ContentFrame.CanGoBack;

    private void OnBackRequested(TitleBar sender, object args)
    {
        if (ContentFrame.CanGoBack) ContentFrame.GoBack();
    }

    private void OnPaneToggleRequested(TitleBar sender, object args) => Nav.IsPaneOpen = !Nav.IsPaneOpen;
}
