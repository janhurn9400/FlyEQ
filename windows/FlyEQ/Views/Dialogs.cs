using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace FlyEQ.Views;

/// <summary>System content dialogs (they bring their own open and close animations).</summary>
public static class Dialogs
{
    public static async Task<bool> ConfirmDelete(XamlRoot root, string name) =>
        await Confirm(root, $"Delete “{name}”?", "The equalizer is removed from this computer.", "Delete");

    public static async Task<bool> Confirm(XamlRoot root, string title, string message, string action)
    {
        var d = new ContentDialog
        {
            XamlRoot = root,
            Title = title,
            Content = message,
            PrimaryButtonText = action,
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Close,
            Style = (Style)Application.Current.Resources["DefaultContentDialogStyle"],
        };
        return await d.ShowAsync() == ContentDialogResult.Primary;
    }
}
