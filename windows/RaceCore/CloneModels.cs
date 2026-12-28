// Clone models as the AirReps community lists them (airpodsreplicas.com, docs/protocol.md → "Chip landscape of the
// clones"). Shown so the user can name their model; never unlocks a command. Mirror of android/race CloneModels.kt
// and RaceKit/CloneModels.swift, all checked against shared/fixtures/clone-models.json.

using System.Text.Json.Nodes;

namespace FlyEQ.Race;

/// <param name="Builder">TigerBuilder, HR, Huilian, Jenny.</param>
/// <param name="Chips">Chip name prefixes as the buds report them (NVKEY 0x1002). Empty for non-Airoha chips.</param>
/// <param name="Features">What the community reports; empty when unknown.</param>
/// <param name="Guess">The unknown-device detection guess that leads to this model.</param>
/// <param name="Headphones">Over-ear headphones (the "Max" replicas): one battery, no case lid.</param>
/// <param name="PresetNames">What Flycc calls the factory presets on this model, by index; null = numbered.</param>
/// <param name="Options">The further settings Flycc shows for this model; null = all FlyEQ knows.</param>
/// <param name="NoiseModes">The noise modes Flycc offers for this model; null = all four.</param>
/// <param name="LiveEQ">Unverified chip whose live custom EQ (<c>0x0E03</c>) was confirmed by ear in a tester's report.</param>
/// <param name="FirmwareProjects">Third number of the firmware version (NVKEY <c>0xFC06</c>, "V310.1.705.59" → 705), the
/// TigerBuilder project that tells models of one chip apart (AirReps Studio's <c>resolveModel</c>). Null when unknown.</param>
/// <param name="DeviceProjects">Byte 1 of the <c>0x2100/09</c> info answer, Flycc's project id (0x81 = the two-mic Max,
/// H25). Null when unknown.</param>
/// <param name="FirmwareMajor">First number of the firmware version, where the project number alone is ambiguous (152 =
/// Max V3P). Null when it doesn't matter.</param>
public sealed record CloneModel(
    string Id, string Name, string Builder, IReadOnlyList<string> Chips, string App, IReadOnlyList<string> Features,
    string? Guess = null, bool Headphones = false, IReadOnlyList<string>? PresetNames = null,
    IReadOnlyList<BudsOption>? Options = null, IReadOnlyList<NoiseControl>? NoiseModes = null, bool LiveEQ = false,
    IReadOnlyList<int>? FirmwareProjects = null, IReadOnlyList<int>? DeviceProjects = null,
    int? FirmwareMajor = null);

public static class CloneModels
{
    /// <summary>Report value when the user does not know their model.</summary>
    public const string Unknown = "unknown";

    private static readonly string[] Full = ["eq", "customEQ", "anc", "touch", "pressureSensitivity", "headTracking", "ancBalance"];
    private static readonly string[] EqTouch = ["eq", "touch"];

    public static readonly IReadOnlyList<CloneModel> All =
    [
        new("tb-pro3-v7", "Pro 3 V7 TB", "TigerBuilder", ["AB1571AM"], "FlyCC", Full, FirmwareProjects: [865]),
        new("tb-pro2-v5.3", "Pro 2 V5.3 TB", "TigerBuilder", ["AB1571AM"], "FlyCC", Full, FirmwareProjects: [705]),
        new("tb-4-v3", "4 V3 TB", "TigerBuilder", ["AB1571AM"], "FlyCC", Full, FirmwareProjects: [605]),
        new("tb-pro2-v5.2", "Pro 2 V5.2 TB", "TigerBuilder", ["AB1562AE", "AB1562E", "AB1562F"], "FlyCC", Full, FirmwareProjects: [505, 52]),
        new("tb-max-v3", "Max V3 TB", "TigerBuilder", ["AB1562AE", "AB1562E"], "FlyCC", Full, Headphones: true,
            PresetNames: ["Z EQ", "Ultra Bass", "Pure Voice"],
            Options: [BudsOption.WearDetection, BudsOption.AncFilter, BudsOption.GameMode, BudsOption.WindNoise,
                BudsOption.WindSensitivity, BudsOption.EndCall],
            NoiseModes: [NoiseControl.Off, NoiseControl.Anc, NoiseControl.Transparency], LiveEQ: true,
            FirmwareProjects: [25], DeviceProjects: [0x81]),
        new("tb-pro1-v4.9", "Pro 1 V4.9", "TigerBuilder", ["AB1562AE"], "FlyCC", Full),
        new("tb-pro3-v6", "Pro 3 V6 TB", "TigerBuilder", ["AB1563E", "AB1562E"], "FlyCC", EqTouch, FirmwareProjects: [82]),
        new("tb-4-v2", "4 V2 TB", "TigerBuilder", ["AB1563E", "AB1562E"], "FlyCC", EqTouch, FirmwareProjects: [62, 65]),
        new("tb-2-v3e", "2 V3E", "TigerBuilder", ["AB1563E", "AB1562E"], "FlyCC", EqTouch, FirmwareProjects: [235]),
        new("tb-max-v3p", "Max V3P", "TigerBuilder", ["AB1561M", "AB1562F"], "FlyCC", [], Headphones: true, FirmwareProjects: [230], FirmwareMajor: 152),
        new("tb-max-v2-metal", "Max V2 Metal", "TigerBuilder", ["AB1561M", "AB1562F"], "FlyCC", [], Headphones: true),
        new("hr-pro2-v5.3", "Pro 2 V5.3 HR", "HR", ["AB1562AE", "AB1562E"], "BullSuper", []),
        new("hr-pro2-v5.2", "Pro 2 V5.2 HR", "HR", ["AB1562AE", "AB1562E"], "BullSuper", []),
        new("huilian-pro3-v7", "Pro 3 V7 Huilian (377H3)", "Huilian", [], "StarFun", [], Guess: "huilian"),
        new("huilian-pro3-v6", "Pro 3 V6 Huilian (247)", "Huilian", [], "StarFun", [], Guess: "huilian"),
        new("huilian-pro2-v5.4", "Pro 2 V5.4 Huilian (377)", "Huilian", [], "StarFun", [], Guess: "huilian"),
        new("huilian-pro2-v5.3", "Pro 2 V5.3 Huilian (277 Pro Max)", "Huilian", [], "StarFun", [], Guess: "huilian"),
        new("huilian-4-v2", "4 V2 Huilian (247)", "Huilian", [], "StarFun", [], Guess: "huilian"),
        new("huilian-3-v1.2", "3 V1.2 Huilian (A10)", "Huilian", [], "StarFun", [], Guess: "huilian"),
        // XiaoBai chip, sold only by Jenny, no companion app (AirReps); recognised by its own GATT service (issue #6).
        new("jenny-pro3-se", "Pro 3 SE (XiaoBai)", "Jenny", [], "none", [], Guess: "xiaobai"),
        // Not in the AirReps table: the earbuds of issue #13, "BES" on the box.
        new("bes-pro2-cs", "Pro 2 BES2600 (CsPro2 Hyb)", "BES", ["BES2600"], "HBluetooth", ["eq", "customEQ", "headTracking"], Guess: "bes",
            Options: [BudsOption.WearDetection, BudsOption.GameMode],
            NoiseModes: [NoiseControl.Off, NoiseControl.Anc, NoiseControl.Transparency]),
    ];

    /// <summary>Models that use the chip the buds reported (e.g. "AB1562AE_Earbuds"), in table order.</summary>
    public static List<CloneModel> Candidates(string? chipName)
    {
        var shortName = chipName?.Split('_')[0].ToUpperInvariant();
        if (string.IsNullOrEmpty(shortName)) return [];
        return All.Where(m => m.Chips.Any(c => shortName.StartsWith(c, StringComparison.Ordinal))).ToList();
    }

    /// <summary>Models for earbuds without RACE, from the detection guess (e.g. "huilian").</summary>
    public static List<CloneModel> CandidatesForGuess(string? guess) => guess == null ? [] : All.Where(m => m.Guess == guess).ToList();

    public static CloneModel? Model(string? id) => All.FirstOrDefault(m => m.Id == id);

    /// <summary>
    /// The model the buds give away themselves, among the chip's candidates: Flycc's project id in the info answer first,
    /// else the project number in the firmware version. Null unless exactly one model fits; the user's own pick always
    /// wins. Read data only, it unlocks nothing a picked model would not.
    /// </summary>
    public static CloneModel? Detect(string? chipName, string? firmware, byte[]? info)
    {
        var candidates = Candidates(chipName);
        if (info is { Length: > 1 } && info[0] == VendorSub.Info)
        {
            var byDevice = candidates.Where(m => m.DeviceProjects?.Contains(info[1]) == true).ToList();
            if (byDevice.Count == 1) return byDevice[0];
        }
        if (FirmwareVersion(firmware) is not (int major, int project)) return null;
        // 152.6.230.x is the Max V3P, 130.6.230.x are small earbuds: there the first number has to fit too.
        var fits = candidates.Where(m => m.FirmwareProjects?.Contains(project) == true && (m.FirmwareMajor ?? major) == major).ToList();
        return fits.Count == 1 ? fits[0] : null;
    }

    /// <summary>"V310.1.705.59" → (310, 705): the first and third of four dotted numbers.</summary>
    public static (int Major, int Project)? FirmwareVersion(string? firmware)
    {
        if (firmware == null) return null;
        var m = System.Text.RegularExpressions.Regex.Match(firmware, @"V?(\d+)\.(\d+)\.(\d+)\.(\d+)");
        return m.Success && int.TryParse(m.Groups[1].Value, out var major) && int.TryParse(m.Groups[3].Value, out var project)
            ? (major, project) : null;
    }

    /// <summary>The report entry for the user's choice (an id from the table or <see cref="Unknown"/>), same keys as RaceKit's <c>ModelReport</c>.</summary>
    public static JsonObject Report(string id)
    {
        var m = Model(id);
        if (m == null) return new JsonObject { ["id"] = Unknown };
        var o = new JsonObject { ["builder"] = m.Builder };
        if (m.Features.Count > 0) o["expected"] = new JsonArray(m.Features.Select(f => (JsonNode)JsonValue.Create(f)!).ToArray());
        o["id"] = m.Id;
        o["name"] = m.Name;
        return o;
    }
}
