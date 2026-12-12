// Flycc vendor channel inside RACE id 0x2100 (AB1571AM). Mirror of android/race Flycc.kt and RaceKit/Flycc.swift,
// see docs/protocol.md. Display names for the UI live in the app; the names here are for the log only.

namespace FlyEQ.Race;

public static class RaceID
{
    public const int Vendor = 0x2100;
    public const int NvkeyRead = 0x0A00;
    public const int Targets = 0x0D00;

    /// <summary>Airoha DSP_REALTIME_PEQ: custom EQ curve, RAM only (verified 2026-12-03).</summary>
    public const int PeqRealtime = 0x0E03;

    /// <summary>Airoha SDK RACE_GET_MMI_COMMON_CONFIG (AB1568 branch), read only. Payload: module id u16 LE.</summary>
    public const int MmiConfigGet = 0x2C83;

    /// <summary>Airoha SDK RACE_GET_A2DP_PARAMETER: codec, bit rate, latency (read only, <see cref="AudioLink"/>).</summary>
    public const int AudioLink = 0x0CCF;

    /// <summary>Airoha SDK RACE_GET_BUILD_VERSION_INFO: board, SDK version, build time (read only).</summary>
    public const int BuildInfo = 0x1E08;

    // Custom EQ slots, as Flycc Android saves them (verified with the CLI 2026-12-05, PeqSlots.cs).
    public const int NvkeyWrite = 0x0A01;
    public const int NvkeyPrepare = 0x0A03;

    /// <summary>Relay to the partner bud: partner address (2 bytes from 0x0D00) + inner frame; answer as indication.</summary>
    public const int Relay = 0x0D01;
    public const int PeqGroupApply = 0x09FD;
    public const int EqSelect = 0x0900;
    public const int EqCurrent = 0x0901;
}

public static class VendorSub
{
    public const int Info = 0x09;
    public const int Settings = 0x0A;
    public const int Status = 0x0D;
    public const int Challenge = 0x0E;
    public const int Set = 0x0F;
}

/// <summary>Setting ids used with <c>0F &lt;id&gt; 00 00 &lt;value&gt;</c>.</summary>
public static class SettingID
{
    public const int WearDetection = 0x01;
    public const int AncFilter = 0x08;
    public const int NoiseControl = 0x09;
    public const int EqPreset = 0x0A;
    public const int GameMode = 0x0B;
    public const int WindNoise = 0x10;
    public const int HeadTracking = 0x14;
    public const int ConversationAwareness = 0x21;
}

public enum NoiseControl { Off = 1, Anc = 2, Transparency = 3, Adaptive = 4 }

public enum EQPreset { SlEq = 0, PureVoice = 1, ElectricSound = 2, HiFi = 3, UltraBass = 4 }

public enum ANCFilter { Traffic = 1, Indoor = 2, Meditation = 3 }

/// <summary>
/// Further Flycc settings (<c>0F &lt;id&gt; 00 00 &lt;value&gt;</c>). In the <c>0A</c> settings array the value sits at
/// index = setting id. Writing needs approval per id in <see cref="OutgoingGuard"/>.
/// </summary>
public enum BudsOption
{
    WearDetection = 0x01,
    AncFilter = 0x08,
    GameMode = 0x0B,
    WindNoise = 0x10,
    HeadTracking = 0x14,
    ConversationAwareness = 0x21,
    // Flycc Android capture 2026-12-05, verified with the CLI the same day (docs/protocol.md).
    PressSensitivityLeft = 0x11,
    PressSensitivityRight = 0x12,
    PressTiming = 0x13,
    WindSensitivity = 0x16,
    EndCall = 0x1A,
}

public static class Flycc
{
    public static NoiseControl? NoiseControlOf(int raw) => Enum.IsDefined(typeof(NoiseControl), raw) ? (NoiseControl)raw : null;
    public static EQPreset? EQPresetOf(int raw) => Enum.IsDefined(typeof(EQPreset), raw) ? (EQPreset)raw : null;
    public static ANCFilter? ANCFilterOf(int raw) => Enum.IsDefined(typeof(ANCFilter), raw) ? (ANCFilter)raw : null;
    public static BudsOption? BudsOptionOf(int raw) => Enum.IsDefined(typeof(BudsOption), raw) ? (BudsOption)raw : null;

    public static readonly NoiseControl[] NoiseModes = Enum.GetValues<NoiseControl>();
    public static readonly EQPreset[] Presets = Enum.GetValues<EQPreset>();
    public static readonly BudsOption[] Options = Enum.GetValues<BudsOption>();

    public static string LogName(this NoiseControl n) => n switch
    {
        NoiseControl.Off => "Off",
        NoiseControl.Anc => "ANC",
        NoiseControl.Transparency => "Transparency",
        _ => "Adaptive",
    };

    public static string DisplayName(this EQPreset p) => p switch
    {
        EQPreset.SlEq => "SL EQ",
        EQPreset.PureVoice => "Pure Voice",
        EQPreset.ElectricSound => "Electric Sound",
        EQPreset.HiFi => "HiFi",
        _ => "Ultra Bass",
    };

    public static string LogName(this BudsOption o) => o switch
    {
        BudsOption.WearDetection => "Wear detection",
        BudsOption.AncFilter => "ANC filter",
        BudsOption.GameMode => "Low-latency mode",
        BudsOption.WindNoise => "Wind noise reduction",
        BudsOption.HeadTracking => "Head Tracking",
        BudsOption.ConversationAwareness => "Conversation Awareness",
        BudsOption.PressSensitivityLeft => "Left stem sensitivity",
        BudsOption.PressSensitivityRight => "Right stem sensitivity",
        BudsOption.PressTiming => "Press timing",
        BudsOption.WindSensitivity => "Wind sensitivity",
        _ => "End call",
    };

    /// <summary>Same spelling as the Swift case and shared/fixtures/clone-models.json, e.g. <c>wearDetection</c>.</summary>
    public static string Key(this BudsOption o)
    {
        var n = o.ToString();
        return char.ToLowerInvariant(n[0]) + n[1..];
    }

    /// <summary>Default of the press sensitivity ("Reset" in Flycc).</summary>
    public const int PressSensitivityDefault = 75;

    /// <summary>Range the press sensitivity was seen and tested in (Flycc's slider, 50–100 %).</summary>
    public static readonly int[] PressSensitivityRange = Enumerable.Range(50, 51).ToArray();

    /// <summary>Press timing byte: low nibble press speed, high nibble long press, each 0 (faster/shorter) … 2.</summary>
    public static int PressTimingValue(int speed, int longPress) => (longPress << 4) | speed;

    /// <summary>Allowed values. For on/off options the first value is "off", the second "on".</summary>
    public static int[] Values(this BudsOption o) => o switch
    {
        BudsOption.WearDetection or BudsOption.GameMode or BudsOption.WindNoise => [0, 1],
        BudsOption.AncFilter => [1, 2, 3],
        BudsOption.HeadTracking => [1, 2, 3],
        // 01 = on (capture: set to 01, read back 01). 02 stood there before it was switched on: off, unconfirmed.
        BudsOption.ConversationAwareness => [2, 1],
        BudsOption.PressSensitivityLeft or BudsOption.PressSensitivityRight => PressSensitivityRange,
        BudsOption.PressTiming => (from l in Enumerable.Range(0, 3) from s in Enumerable.Range(0, 3) select PressTimingValue(s, l)).ToArray(),
        BudsOption.WindSensitivity => [0, 1, 2],
        _ => [0, 1],
    };

    public static bool IsToggle(this BudsOption o) =>
        o is BudsOption.WearDetection or BudsOption.GameMode or BudsOption.WindNoise or BudsOption.ConversationAwareness;

    public static int? OnValue(this BudsOption o) => o.IsToggle() ? o.Values()[1] : null;
    public static int? OffValue(this BudsOption o) => o.IsToggle() ? o.Values()[0] : null;
}

public sealed record Level(int Percent, bool Charging)
{
    public static Level FromByte(int b) => new(b & 0x7F, (b & 0x80) != 0);
}

public sealed record Battery(Level Left, Level Right, Level Case, bool LidOpen)
{
    /// <summary>From <c>&lt;right&gt; &lt;left&gt; &lt;case&gt; &lt;flags&gt;</c>.</summary>
    public static Battery Of(int right, int left, int @case, int flags) =>
        new(Level.FromByte(left), Level.FromByte(right), Level.FromByte(@case), (flags & 0x80) != 0);
}

/// <summary>The settings array returned by <c>0x2100 / 0A</c> (payload incl. the leading 0A).</summary>
public sealed class DeviceSettings(byte[] raw) : IEquatable<DeviceSettings>
{
    public const int NoiseControlIndex = 9;
    public const int AncFilterIndex = 8;

    /// <summary>
    /// High nibble: number of EQ groups (5 factory presets, +1 per custom slot ever saved), low nibble: the selected
    /// group, 0-based.
    /// </summary>
    public const int EqPresetIndex = 10;

    /// <summary>EQ groups the settings byte announces: AB1571AM 5 + 4 custom slots, the Max V3 TB (AB1562E) only 3.</summary>
    public const int GroupMin = 3, GroupMax = 9;

    public byte[] Raw { get; } = raw;

    public NoiseControl? NoiseControl => Byte(NoiseControlIndex) is { } b ? Flycc.NoiseControlOf(b) : null;
    public ANCFilter? AncFilter => Byte(AncFilterIndex) is { } b ? Flycc.ANCFilterOf(b) : null;

    public EQPreset? EqPreset => EqSelection is { } s && s <= Flycc.Presets.Length ? Flycc.EQPresetOf(s - 1) : null;

    /// <summary>The selected EQ group as <c>0x0900</c> counts it: 1–5 factory presets, 6+ custom slots.</summary>
    public int? EqSelection
    {
        get
        {
            if (Byte(EqPresetIndex) is not { } b) return null;
            int groups = b >> 4, index = b & 0x0F;
            if (groups < GroupMin || groups > GroupMax || index >= groups) return null;
            return index + 1;
        }
    }

    /// <summary>How many factory presets the buds have (high nibble of the EQ byte, at most the five FlyEQ knows).</summary>
    public int? EqPresetCount
    {
        get
        {
            if (Byte(EqPresetIndex) is not { } b) return null;
            var groups = b >> 4;
            return groups >= GroupMin && groups <= GroupMax ? Math.Min(groups, Flycc.Presets.Length) : null;
        }
    }

    /// <summary>Layout of the Flycc settings answer as on AB1571AM. Used to allow experimental writes on other chips.</summary>
    public bool LooksLikeFlycc =>
        Raw.Length > EqPresetIndex && Raw[0] == VendorSub.Settings && NoiseControl != null && EqSelection != null;

    /// <summary>
    /// The full AB1571AM layout (every known setting index present, 5 or more EQ groups). Custom EQ on unverified chips
    /// needs it; a shorter layout such as the Max V3 TB's only gets noise, presets and options.
    /// </summary>
    public bool HasFullFlyccLayout =>
        LooksLikeFlycc && Raw.Length > (int)BudsOption.ConversationAwareness && (EqPresetCount ?? 0) >= 5;

    /// <summary>Raw value of a further setting (index = setting id).</summary>
    public int? Value(BudsOption option) => Byte((int)option);

    /// <summary>On/off state of a switch option; null if unknown or not a switch.</summary>
    public bool? IsOn(BudsOption option)
    {
        if (Value(option) is not { } v || option.OnValue() is not { } on) return null;
        return v == on;
    }

    public sealed record Change(int Index, int Before, int After);

    /// <summary>Every byte that differs.</summary>
    public List<Change> Diff(DeviceSettings other)
    {
        var o = new List<Change>();
        for (var i = 0; i < Math.Max(Raw.Length, other.Raw.Length); i++)
        {
            int a = Byte(i) ?? -1, b = other.Byte(i) ?? -1;
            if (a != b) o.Add(new Change(i, a, b));
        }
        return o;
    }

    public int? Byte(int i) => i < Raw.Length ? Raw[i] : null;

    /// <summary>A copy with one byte changed (mock buds, tests).</summary>
    public DeviceSettings With(int index, int value)
    {
        var c = (byte[])Raw.Clone();
        c[index] = (byte)value;
        return new DeviceSettings(c);
    }

    public bool Equals(DeviceSettings? o) => o is not null && o.Raw.SameAs(Raw);
    public override bool Equals(object? obj) => Equals(obj as DeviceSettings);
    public override int GetHashCode() => Raw.Length;
}

/// <summary>Everything we understand about a received frame.</summary>
public abstract record FlyccMessage
{
    public sealed record BatteryMsg(Battery Battery) : FlyccMessage;
    public sealed record Settings(DeviceSettings Value) : FlyccMessage;
    public sealed record SetAck(int Setting, bool Ok) : FlyccMessage;
    public sealed record NoiseControlChanged(NoiseControl Value) : FlyccMessage;
    public sealed record GameModeChanged(bool On) : FlyccMessage;
    public sealed record StatusEvent(int Event) : FlyccMessage;
    public sealed record Info(byte[] Data) : FlyccMessage;
    public sealed record NvkeyValue(byte[] Value) : FlyccMessage;

    /// <summary>Answer to <c>0x0E03</c>: status 00 = accepted.</summary>
    public sealed record PeqAck(bool Ok) : FlyccMessage;
    public sealed record Other(RacePacket Packet) : FlyccMessage;

    public static FlyccMessage Of(RacePacket p)
    {
        var d = p.Payload;
        if (p.Type is RaceType.Command or RaceType.CommandNoResponse) return new Other(p);
        if (p.Id == RaceID.PeqRealtime) return new PeqAck(d.Length > 0 && d[0] == 0);
        if (p.Id == RaceID.NvkeyRead) return new NvkeyValue(d.Length > 2 ? d[2..] : []);
        if (p.Id != RaceID.Vendor || d.Length == 0) return new Other(p);
        switch (d[0])
        {
            case VendorSub.Status:
                if (d.Length >= 6 && (d[1] == 0x00 || d[1] == 0x05)) return new BatteryMsg(Battery.Of(d[2], d[3], d[4], d[5]));
                if (d.Length >= 3 && d[1] == 0x08)
                    return Flycc.NoiseControlOf(d[2]) is { } n ? new NoiseControlChanged(n) : new StatusEvent(d[1]);
                // AB1562E (Max V3 TB): 0D 01 <R> <L> <case> <flags> <mode> 00; Off is not pushed.
                if (d.Length >= 7 && d[1] == 0x01)
                    return Flycc.NoiseControlOf(d[6]) is { } m ? new NoiseControlChanged(m) : new StatusEvent(d[1]);
                if (d.Length >= 3 && d[1] == 0x07) return new GameModeChanged(d[2] != 0);
                if (d.Length >= 2) return new StatusEvent(d[1]);
                return new Other(p);
            case VendorSub.Settings:
                return d.Length > DeviceSettings.EqPresetIndex ? new Settings(new DeviceSettings(d)) : new Other(p);
            case VendorSub.Set:
                return d.Length >= 5 ? new SetAck(d[1], d[2] == 1 && d[3] == 0 && d[4] == 0) : new Other(p);
            case VendorSub.Info:
                return new Info(d);
            default:
                return new Other(p);
        }
    }

    /// <summary>The battery part at the end of the <c>09</c> info answer has the same layout as the status push.</summary>
    public static Battery? BatteryFromInfo(byte[] d)
    {
        if (d.Length < 12 || d[0] != VendorSub.Info) return null;
        var n = d.Length;
        return Battery.Of(d[n - 4], d[n - 3], d[n - 2], d[n - 1]);
    }
}

/// <summary>Frames the app sends. Every one of them must pass <see cref="OutgoingGuard"/>.</summary>
public static class FlyccCommand
{
    /// <summary><c>0x2100 / 09</c>: device info. Flycc on iOS sends prj = 0x45.</summary>
    public static byte[] RequestInfo(int prj = 0x45) =>
        RaceFrame.Encode(RaceType.Command, RaceID.Vendor, Bytes.Of(VendorSub.Info, 0x44, prj, 0x56, 0x49, 0x43, prj));

    /// <summary><c>0x2100 / 0A</c>: read all settings. Starts the 0D status push.</summary>
    public static byte[] RequestSettings() => RaceFrame.Encode(RaceType.Command, RaceID.Vendor, Bytes.Of(VendorSub.Settings));

    /// <summary><c>0x0A00</c>: read an NVKEY (read only).</summary>
    public static byte[] RequestNVKey(int key, int maxLength = 1000) =>
        RaceFrame.Encode(RaceType.Command, RaceID.NvkeyRead, Bytes.Concat(Bytes.Le16(key), Bytes.Le16(maxLength)));

    public static byte[] Set(NoiseControl noise) => Set(SettingID.NoiseControl, (int)noise);
    public static byte[] Set(EQPreset preset) => Set(SettingID.EqPreset, (int)preset);
    public static byte[] Set(BudsOption option, int value) => Set((int)option, value);

    /// <summary><c>0x2C83</c>: read one MMI config module (SDK AB1568 branch, read only).</summary>
    public static byte[] RequestMMIConfig(int module) => RaceFrame.Encode(RaceType.Command, RaceID.MmiConfigGet, Bytes.Le16(module));

    /// <summary><c>0x0CCF</c>: audio stream info (read only, no payload).</summary>
    public static byte[] RequestAudioLink() => RaceFrame.Encode(RaceType.Command, RaceID.AudioLink);

    /// <summary><c>0x1E08</c>: firmware build info (read only, no payload).</summary>
    public static byte[] RequestBuildInfo() => RaceFrame.Encode(RaceType.Command, RaceID.BuildInfo);

    /// <summary>
    /// <c>0x0E03</c>: custom EQ curve (DSP realtime PEQ, RAM only). Coefficients for 44.1 and 48 kHz.
    /// Replaces the active preset curve until a preset is selected again.
    /// </summary>
    public static byte[] RealtimePEQ(IReadOnlyList<PEQBand> bands, double masterGain = 0.0) =>
        RaceFrame.Encode(RaceType.Command, RaceID.PeqRealtime, AirohaPEQ.RealtimePayload(bands, masterGain));

    /// <summary><c>0x2100 / 0F &lt;setting&gt; 00 00 &lt;value&gt;</c>, byte layout exactly as Flycc.</summary>
    internal static byte[] Set(int setting, int value) =>
        RaceFrame.Encode(RaceType.Command, RaceID.Vendor, Bytes.Of(VendorSub.Set, setting, 0, 0, value));
}
