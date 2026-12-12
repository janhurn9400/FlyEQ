// Settings and custom EQs, kept as JSON in %LOCALAPPDATA%\FlyEQ (the app is unpackaged, so no ApplicationData).

using System.Text.Json;
using System.Text.Json.Serialization;
using FlyEQ.Race;

namespace FlyEQ.Model;

public enum ConnectionMode { Bluetooth, Bridge, Demo }

public sealed class AppSettings
{
    public ConnectionMode Connection { get; set; } = ConnectionMode.Bluetooth;

    /// <summary>Address of the Mac running <c>racekit-demo bridge</c>, e.g. <c>10.211.55.2</c> or <c>10.211.55.2:47100</c>.</summary>
    public string BridgeAddress { get; set; } = "10.211.55.2";

    /// <summary>The custom EQ that played last (played again on reconnect).</summary>
    public string? ActiveCustomId { get; set; }

    /// <summary>The buds' EQ selection the live EQ played over. If another device changed it meanwhile, the live EQ
    /// is not sent again on reconnect (as on iOS).</summary>
    public int? ActiveOverSelection { get; set; }
}

/// <summary>Stored form of a custom EQ: parameters only, never RACE bytes.</summary>
public sealed record StoredEQ(string Id, string Name, int Mode, double[] Tone, int? Base, double[][] Bands, int? Theme)
{
    public static StoredEQ From(CustomEQ e) =>
        new(e.Id, e.Name, (int)e.Mode, [.. e.Tone], e.Base is { } b ? (int)b : null,
            e.Bands.Select(b => new[] { b.Frequency, b.Gain, b.Q }).ToArray(), e.Theme);

    public CustomEQ? ToEQ()
    {
        if (Bands.Any(b => b.Length != 3)) return null;
        return new CustomEQ
        {
            Id = Id, Name = Name, Mode = Enum.IsDefined(typeof(EQMode), Mode) ? (EQMode)Mode : EQMode.Parametric, Tone = Tone,
            Base = Base is { } b ? Flycc.EQPresetOf(b) : null, Theme = Theme,
            Bands = Bands.Select(b => new PEQBand(b[0], b[1], b[2])).ToList(),
        }.Sanitized;
    }
}

public static class Store
{
    private static readonly string Dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "FlyEQ");
    private static readonly JsonSerializerOptions Json = new() { WriteIndented = true, Converters = { new JsonStringEnumConverter() } };

    public static AppSettings LoadSettings() => Load<AppSettings>("settings.json") ?? new AppSettings();

    public static void SaveSettings(AppSettings s) => Save("settings.json", s);

    public static List<CustomEQ> LoadEQs() =>
        (Load<List<StoredEQ>>("custom-eqs.json") ?? []).Select(e => e.ToEQ()).OfType<CustomEQ>().ToList();

    public static void SaveEQs(IEnumerable<CustomEQ> eqs) => Save("custom-eqs.json", eqs.Select(StoredEQ.From).ToList());

    private static T? Load<T>(string name)
    {
        try
        {
            var path = Path.Combine(Dir, name);
            return File.Exists(path) ? JsonSerializer.Deserialize<T>(File.ReadAllText(path), Json) : default;
        }
        catch (Exception)
        {
            return default;
        }
    }

    private static void Save<T>(string name, T value)
    {
        try
        {
            Directory.CreateDirectory(Dir);
            var path = Path.Combine(Dir, name);
            File.WriteAllText(path + ".tmp", JsonSerializer.Serialize(value, Json));
            File.Move(path + ".tmp", path, overwrite: true);
        }
        catch (Exception)
        {
            // Not fatal: the EQs stay in memory for this run.
        }
    }
}
