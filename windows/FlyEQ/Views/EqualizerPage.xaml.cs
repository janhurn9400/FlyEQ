using System.Collections.ObjectModel;
using FlyEQ.Race;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media.Animation;
using Microsoft.UI.Xaml.Navigation;

namespace FlyEQ.Views;

public sealed record PresetItem(EQPreset Preset, string Name);

public sealed record EQItem(string Id, string Name, string Subtitle, IReadOnlyList<PEQBand> Bands);

public sealed partial class EqualizerPage : Page
{
    private readonly ObservableCollection<EQItem> _custom = [];
    private readonly ObservableCollection<PresetItem> _presets = [];
    private bool _updating;
    private string? _editing;

    public EqualizerPage()
    {
        InitializeComponent();
        CustomList.ItemsSource = _custom;
        PresetList.ItemsSource = _presets;
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        App.Model.Changed += Refresh;
        Refresh();
        // Back from the editor: the big curve flies back into its row.
        if (e.NavigationMode == NavigationMode.Back && _editing != null
            && ConnectedAnimationService.GetForCurrentView().GetAnimation("eqCurveBack") is { } anim
            && _custom.FirstOrDefault(i => i.Id == _editing) is { } item)
        {
            CustomList.ScrollIntoView(item);
            CustomList.UpdateLayout();
            _ = CustomList.TryStartConnectedAnimationAsync(anim, item, "MiniCurve");
        }
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e) => App.Model.Changed -= Refresh;

    private void Refresh()
    {
        var m = App.Model;
        var s = m.State;
        _updating = true;

        var presets = m.Presets.Select(p => new PresetItem(p, p.DisplayName())).ToList();
        if (!presets.SequenceEqual(_presets)) { _presets.Clear(); foreach (var p in presets) _presets.Add(p); }
        PresetList.SelectedItem = m.ActiveCustomId == null && s.EqPreset is { } cur ? _presets.FirstOrDefault(p => p.Preset == cur) : null;
        PresetList.IsEnabled = m.CanWrite;

        var items = m.CustomEQs.Select(e => new EQItem(e.Id, e.Name, Subtitle(e), e.Bands)).ToList();
        // Update in place so the list animates additions and removals instead of rebuilding.
        for (var i = _custom.Count - 1; i >= 0; i--) if (items.All(x => x.Id != _custom[i].Id)) _custom.RemoveAt(i);
        for (var i = 0; i < items.Count; i++)
        {
            var at = _custom.ToList().FindIndex(x => x.Id == items[i].Id);
            if (at < 0) _custom.Insert(i, items[i]);
            else if (_custom[at] != items[i]) _custom[at] = items[i];
        }
        CustomList.SelectedItem = _custom.FirstOrDefault(i => i.Id == m.ActiveCustomId);
        EmptyText.Visibility = _custom.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        _updating = false;

        string? notice = !s.IsReady ? "Connect your earbuds to change the sound."
            : s.Settings != null && !m.AllowsCustomEQ ? "These earbuds play factory presets only; custom equalizers are not unlocked for their chip." : null;
        Notice.Message = notice ?? "";
        Notice.IsOpen = notice != null;
        ErrorBar.Message = m.Error ?? "";
        ErrorBar.IsOpen = m.Error != null;
    }

    private static string Subtitle(CustomEQ e)
    {
        var mode = e.Mode switch { EQMode.Basic => "Simple", EQMode.Graphic => "10 bands", _ => "Parametric" };
        return $"{mode} · on {(e.Base is { } b ? b.DisplayName() : "flat")}";
    }

    private async void OnPresetClick(object sender, ItemClickEventArgs e)
    {
        if (_updating || e.ClickedItem is not PresetItem p) return;
        await App.Model.SetPreset(p.Preset);
    }

    private void OnCustomClick(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is EQItem item && App.Model.Find(item.Id) is { } eq) App.Model.Play(eq);
    }

    private void OnNew(object sender, RoutedEventArgs e)
    {
        var eq = App.Model.NewEQ();
        Refresh();
        Edit(eq.Id);
    }

    private void OnEdit(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is string id) Edit(id);
    }

    public void Edit(string id)
    {
        _editing = id;
        if (_custom.FirstOrDefault(i => i.Id == id) is { } item)
        {
            CustomList.ScrollIntoView(item);
            CustomList.UpdateLayout();
            CustomList.PrepareConnectedAnimation("eqCurve", item, "MiniCurve");
        }
        Frame.Navigate(typeof(EQEditorPage), id, new SuppressNavigationTransitionInfo());
    }

    private void OnDuplicate(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is string id) App.Model.Duplicate(id);
    }

    private async void OnDelete(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is not string id || App.Model.Find(id) is not { } eq) return;
        if (await Dialogs.ConfirmDelete(XamlRoot, eq.Name)) App.Model.Delete(id);
    }

    private void OnErrorClosed(InfoBar sender, InfoBarClosedEventArgs args) => App.Model.ClearError();
}
