// Two read-only queries from the Airoha SDK, verified on AB1571AM with the CLI on 2026-12-08 (docs/protocol.md,
// "Read-only SDK commands"). Mirror of android/race AudioLink.kt and RaceKit/AudioLink.swift.

using System.Text.RegularExpressions;

namespace FlyEQ.Race;

/// <summary>
/// What the buds report about the Bluetooth audio stream (<c>0x0CCF</c> GET_A2DP_PARAMETER). Valid only while audio
/// plays; without a stream the status byte is 1.
/// </summary>
/// <param name="CodecId">0 SBC, 2 AAC, anything else a vendor codec.</param>
/// <param name="BitRate">Bits per second.</param>
/// <param name="Latency">Microseconds.</param>
public sealed record AudioLink(int CodecId, int BitRate, int Latency)
{
    public string CodecName => CodecId switch { 0 => "SBC", 2 => "AAC", _ => $"Codec 0x{CodecId:X2}" };

    /// <summary>e.g. "AAC · 256 kbit/s · 140 ms" (bit rate left out when the buds report none).</summary>
    public string Summary
    {
        get
        {
            var parts = new List<string> { CodecName };
            if (BitRate > 0) parts.Add($"{BitRate / 1000} kbit/s");
            parts.Add($"{(int)Math.Round(Latency / 1000.0, MidpointRounding.AwayFromZero)} ms");
            return string.Join(" · ", parts);
        }
    }

    /// <summary>From the answer payload: status, preferred rate, latency u32 LE (µs), codec, bitpool min/max, bit rate u32 LE.</summary>
    public static AudioLink? Parse(byte[] d)
    {
        if (d.Length != 13 || d[0] != 0) return null;
        int U32(int i) => d[i] | (d[i + 1] << 8) | (d[i + 2] << 16) | (d[i + 3] << 24);
        return new AudioLink(d[6], U32(9), U32(2));
    }
}

/// <summary>The firmware build (<c>0x1E08</c> GET_BUILD_VERSION_INFO): three NUL-padded ASCII fields after a status byte.</summary>
public sealed partial record BuildInfo(string Board, string Sdk, string BuildTime)
{
    /// <summary>The SDK version alone, e.g. <c>3.10.0</c>.</summary>
    public string? SdkVersion => SdkRegex().Match(Sdk) is { Success: true } m ? m.Groups[1].Value : null;

    /// <summary>The build date as <c>2026-06-15</c>.</summary>
    public string? BuildDate => DateRegex().Match(BuildTime) is { Success: true } m ? m.Value.Replace('/', '-') : null;

    /// <summary>e.g. "2026-06-15 · SDK 3.10.0".</summary>
    public string Summary => string.Join(" · ", new[] { BuildDate, SdkVersion is { } v ? $"SDK {v}" : null }.Where(s => s != null));

    public static BuildInfo? Parse(byte[] d)
    {
        if (d.Length < 1 + 16 + 48 + 48 || d[0] != 0) return null;
        string Text(int from, int count) =>
            new(d.Skip(from).Take(count).TakeWhile(b => b != 0).Where(b => b is >= 32 and <= 126).Select(b => (char)b).ToArray());
        var info = new BuildInfo(Text(1, 16), Text(17, 48), Text(65, 48));
        return info.Sdk.Length == 0 && info.BuildTime.Length == 0 ? null : info;
    }

    [GeneratedRegex(@"V(\d+(\.\d+)*)")] private static partial Regex SdkRegex();
    [GeneratedRegex(@"^\d{4}/\d{2}/\d{2}")] private static partial Regex DateRegex();
}
