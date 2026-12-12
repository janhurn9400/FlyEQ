using FlyEQ.Race;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media.Animation;
using Microsoft.UI.Xaml.Navigation;

namespace FlyEQ.Views;

public sealed partial class EQEditorPage : Page
{
    private CustomEQ _eq = null!;
    private bool _updating;
    private readonly List<Slider> _toneSliders = [];
    private readonly List<Slider> _bandSliders = [];
    private readonly List<TextBlock> _bandValues = [];
    private static readonly string[] ToneNames = ["Bass", "Mids", "Treble"];

    public EQEditorPage()
    {
        InitializeComponent();
        BuildControls();
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        if (e.Parameter is not string id || App.Model.Find(id) is not { } eq) return;
        _eq = eq;
        App.Model.Changed += OnModelChanged;
        Show();
        // The small curve of the list row grows into this one; name and controls come in alongside.
        ConnectedAnimationService.GetForCurrentView().GetAnimation("eqCurve")?.TryStart(BigCurve, [NameBox, Controls]);
        if (App.Model.AllowsCustomEQ && App.Model.ActiveCustomId != _eq.Id) App.Model.Play(_eq);
    }

    protected override void OnNavigatingFrom(NavigatingCancelEventArgs e)
    {
        App.Model.Changed -= OnModelChanged;
        if (e.NavigationMode == NavigationMode.Back)
            ConnectedAnimationService.GetForCurrentView().PrepareToAnimate("eqCurveBack", BigCurve);
    }

    private void BuildControls()
    {
        for (var i = 0; i < 3; i++)
        {
            var s = new Slider { Header = ToneNames[i], Minimum = ToneEQ.Min, Maximum = ToneEQ.Max, StepFrequency = 1, TickFrequency = 1,
                TickPlacement = TickPlacement.Outside, SnapsTo = SliderSnapsTo.StepValues, Tag = i };
            s.ValueChanged += OnToneChanged;
            _toneSliders.Add(s);
            BasicPanel.Children.Add(s);
        }
        for (var i = 0; i < GraphicEQ.Frequencies.Length; i++)
        {
            GraphicPanel.ColumnDefinitions.Add(new ColumnDefinition());
            var value = new TextBlock { HorizontalAlignment = HorizontalAlignment.Center, Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"] };
            var s = new Slider { Orientation = Orientation.Vertical, Height = 200, Minimum = GraphicEQ.Min, Maximum = GraphicEQ.Max, StepFrequency = 1,
                TickFrequency = 6, TickPlacement = TickPlacement.Outside, HorizontalAlignment = HorizontalAlignment.Center, Tag = i };
            s.ValueChanged += OnBandChanged;
            var label = new TextBlock { Text = GraphicEQ.Labels[i], HorizontalAlignment = HorizontalAlignment.Center,
                Foreground = (Microsoft.UI.Xaml.Media.Brush)Application.Current.Resources["TextFillColorSecondaryBrush"],
                Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"] };
            var col = new StackPanel { Spacing = 6, Children = { value, s, label } };
            Grid.SetColumn(col, i);
            GraphicPanel.Children.Add(col);
            _bandSliders.Add(s);
            _bandValues.Add(value);
        }
        // Frequency axis under the curve (log scale, same mapping as EQCurve).
        foreach (var (hz, text) in new[] { (20.0, "20 Hz"), (100.0, "100"), (1000.0, "1k"), (10000.0, "10k"), (20000.0, "20 kHz") })
        {
            var t = new TextBlock { Text = text, Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"],
                Foreground = (Microsoft.UI.Xaml.Media.Brush)Application.Current.Resources["TextFillColorTertiaryBrush"] };
            var x = Math.Log10(hz / 20) / 3;
            t.HorizontalAlignment = x <= 0 ? HorizontalAlignment.Left : x >= 1 ? HorizontalAlignment.Right : HorizontalAlignment.Left;
            AxisLabels.Children.Add(t);
            AxisLabels.SizeChanged += (_, _) =>
            {
                if (x > 0 && x < 1) t.Margin = new Thickness(x * AxisLabels.ActualWidth - 8, 0, 0, 0);
            };
        }
        BaseBox.Items.Add("Flat");
        foreach (var p in Flycc.Presets) BaseBox.Items.Add($"On {p.DisplayName()}");
    }

    private void Show()
    {
        _updating = true;
        if (NameBox.Text != _eq.Name) NameBox.Text = _eq.Name;
        BigCurve.Bands = _eq.Bands;
        ModeBar.SelectedItem = ModeBar.Items.First(i => (string)i.Tag == _eq.Mode.ToString());
        BasicPanel.Visibility = _eq.Mode == EQMode.Basic ? Visibility.Visible : Visibility.Collapsed;
        GraphicPanel.Visibility = _eq.Mode == EQMode.Graphic ? Visibility.Visible : Visibility.Collapsed;
        ParametricText.Visibility = _eq.Mode == EQMode.Parametric ? Visibility.Visible : Visibility.Collapsed;
        for (var i = 0; i < 3; i++) _toneSliders[i].Value = _eq.Tone.ElementAtOrDefault(i);
        if (_eq.Mode == EQMode.Graphic)
            for (var i = 0; i < _bandSliders.Count; i++)
            {
                _bandSliders[i].Value = _eq.Bands[i].Gain;
                _bandValues[i].Text = $"{_eq.Bands[i].Gain:+0;−0;0}";
            }
        var presets = App.Model.Presets;
        BaseBox.SelectedIndex = _eq.Base is { } b ? (int)b + 1 : 0;
        for (var i = 1; i < BaseBox.Items.Count; i++)
            ((ComboBoxItem?)BaseBox.ContainerFromIndex(i))?.SetValue(IsEnabledProperty, presets.Contains((EQPreset)(i - 1)));
        _updating = false;
        ShowStatus();
    }

    private void ShowStatus()
    {
        var m = App.Model;
        var playing = m.ActiveCustomId == _eq.Id && m.State.IsReady;
        PlayButton.IsChecked = playing;
        PlayButton.IsEnabled = m.AllowsCustomEQ;
        PlayText.Text = playing ? "Playing" : "Play";
        PlayIcon.Glyph = playing ? "" : "";
        ErrorBar.Message = m.Error ?? "";
        ErrorBar.IsOpen = m.Error != null;
        Footnote.Text = m.AllowsCustomEQ
            ? "Changes play live on the earbuds while you edit, on top of the factory tuning. They stay on this computer."
            : "Connect earbuds that support custom equalizers to hear your changes.";
    }

    private void OnModelChanged()
    {
        if (App.Model.Find(_eq.Id) is { } eq && eq != _eq) { _eq = eq; Show(); }
        else ShowStatus();
    }

    private void Commit(CustomEQ eq)
    {
        _eq = eq;
        BigCurve.Bands = eq.Bands;
        App.Model.Update(eq, play: App.Model.AllowsCustomEQ);
    }

    private void OnToneChanged(object sender, RangeBaseValueChangedEventArgs e)
    {
        if (_updating || _eq.Mode != EQMode.Basic) return;
        Commit(_eq.WithTone((int)((Slider)sender).Tag, e.NewValue));
    }

    private void OnBandChanged(object sender, RangeBaseValueChangedEventArgs e)
    {
        if (_updating || _eq.Mode != EQMode.Graphic) return;
        var i = (int)((Slider)sender).Tag;
        _bandValues[i].Text = $"{Math.Round(e.NewValue):+0;−0;0}";
        Commit(_eq.WithGraphicGain(i, e.NewValue));
    }

    private async void OnModeChanged(SelectorBar sender, SelectorBarSelectionChangedEventArgs args)
    {
        if (_updating || sender.SelectedItem?.Tag is not string tag || !Enum.TryParse<EQMode>(tag, out var mode) || mode == _eq.Mode) return;
        if (!_eq.SwitchIsLossless(mode) && !await Dialogs.Confirm(XamlRoot, "Simplify this equalizer?",
                "The curve is approximated with fewer controls. Small details may change.", "Simplify"))
        {
            Show();
            return;
        }
        Commit(_eq.WithMode(mode));
        Show();
    }

    private void OnBaseChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_updating || BaseBox.SelectedIndex < 0) return;
        EQPreset? b = BaseBox.SelectedIndex == 0 ? null : (EQPreset)(BaseBox.SelectedIndex - 1);
        if (b != _eq.Base) Commit(_eq with { Base = b });
    }

    private void OnNameChanged(object sender, TextChangedEventArgs e)
    {
        if (_updating || string.IsNullOrWhiteSpace(NameBox.Text) || NameBox.Text == _eq.Name) return;
        _eq = _eq with { Name = NameBox.Text.Trim() };
        App.Model.Update(_eq, play: false);
    }

    private void OnPlay(object sender, RoutedEventArgs e)
    {
        if (App.Model.AllowsCustomEQ) App.Model.Play(_eq);
        ShowStatus();
    }

    private void OnReset(object sender, RoutedEventArgs e)
    {
        Commit(_eq.Reset());
        Show();
    }

    private async void OnDelete(object sender, RoutedEventArgs e)
    {
        if (!await Dialogs.ConfirmDelete(XamlRoot, _eq.Name)) return;
        App.Model.Delete(_eq.Id);
        if (Frame.CanGoBack) Frame.GoBack();
    }
}
