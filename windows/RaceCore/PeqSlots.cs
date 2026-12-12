// Custom EQ slots stored on the buds ("Customize 1–4"), the way Flycc Android 2.0.29 saves them.
// HCI capture 2026-12-05, verified with tools/race_cli.py peq-save on both buds (docs/protocol.md).
// Mirror of android/race PeqSlots.kt, RaceKit/PEQSlots.swift and tools/peq_slots.py.
//
// Per slot n (0…3), each NVKEY first to the partner bud (relay 0x0D01), then to the agent, every write preceded
// by 0x0A03 <data length>:
//   0xEF00+n  UI data (the bands as the editor shows them)
//   0xEF10+n  extra: 0x65+n, group 6+n, 44100, band count
//   0xE42C+n  coefficients: the 0x0E03 payload without its leading 00, 48 kHz block first
// A slot not yet in the PEQ group list 0xE402 is appended there. Then 0x09FD 00 <key> and 0x0900 00 00 <index>.
// 0xE430 ("slot 5") holds a flat system curve and is never written.

namespace FlyEQ.Race;

public sealed record SlotKeys(int Ui, int Extra, int Coef);

public sealed record GroupEntry(int Path, int Key);

public static class PEQSlots
{
    public const int Count = 4;
    public const int UiBase = 0xEF00;
    public const int ExtraBase = 0xEF10;
    public const int CoefBase = 0xE42C;
    public const int GroupList = 0xE402;

    /// <summary>Swift's <c>rounded()</c>: half away from zero.</summary>
    internal static double RoundHalfAway(double v) => v < 0 ? -Math.Floor(-v + 0.5) : Math.Floor(v + 0.5);

    /// <summary>Rate order Flycc uses for saved slots.</summary>
    public static readonly IReadOnlyList<double> Rates = [48000.0, 44100.0];

    /// <summary>Flycc's starting point for a custom EQ, also what "reset slot" writes: ten bands at 0 dB, Q 2.</summary>
    public static readonly IReadOnlyList<PEQBand> FlatBands =
        new[] { 32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000 }.Select(f => new PEQBand(f, 0.0, 2.0)).ToList();

    /// <summary>Keys a group list may contain: the five factory presets, their path-1 variants and the custom slots.</summary>
    internal static readonly HashSet<int> GroupKeys =
        [.. Enumerable.Range(0, 5).Select(i => 0xE410 + i), 0xE42A, 0xE42B, .. Enumerable.Range(0, Count).Select(i => CoefBase + i)];

    public static SlotKeys Keys(int slot)
    {
        if (slot < 0 || slot >= Count) throw new ArgumentOutOfRangeException(nameof(slot));
        return new SlotKeys(UiBase + slot, ExtraBase + slot, CoefBase + slot);
    }

    /// <summary><c>0xEF00+n</c>: <c>01 00 00 00</c>, ten 18-byte records, one trailing <c>00</c>. Unused records: type <c>00 00 02</c>, rest 0.</summary>
    public static byte[] UiData(IReadOnlyList<PEQBand> bands)
    {
        var parts = new List<byte[]> { Bytes.Of(1, 0, 0, 0) };
        for (var i = 0; i < AirohaPEQ.MaxBands; i++)
        {
            if (i < bands.Count)
            {
                var b = bands[i];
                parts.Add(Bytes.Concat(
                    Bytes.Of(0, 1, 2),
                    Bytes.Le32((long)RoundHalfAway(b.Frequency * 100)),
                    Bytes.Le32((long)RoundHalfAway(b.Gain * 100)),
                    Bytes.Le32((long)(b.Frequency / b.Q * 100)),
                    Bytes.Le16((int)RoundHalfAway(b.Q * 100)),
                    Bytes.Of(0)));
            }
            else
            {
                parts.Add(Bytes.Concat(Bytes.Of(0, 0, 2), new byte[15]));
            }
        }
        parts.Add(Bytes.Of(0));
        return Bytes.Concat([.. parts]);
    }

    /// <summary>Bands from <c>0xEF00+n</c>; null when the slot is empty or the layout is unknown.</summary>
    public static List<PEQBand>? DecodeUI(byte[] d)
    {
        if (d.Length != 185 || !(d[0] == 1 && d[1] == 0 && d[2] == 0 && d[3] == 0)) return null;
        var bands = new List<PEQBand>();
        for (var i = 0; i < AirohaPEQ.MaxBands; i++)
        {
            var r = 4 + 18 * i;
            if (!(d[r] == 0 && d[r + 1] == 1 && d[r + 2] == 2)) continue;
            var hz = U32(d, r + 3) / 100.0;
            var gain = unchecked((int)U32(d, r + 7)) / 100.0;
            var q = d.U16(r + 15) / 100.0;
            bands.Add(new PEQBand(hz, gain, q));
        }
        return bands;
    }

    /// <summary><c>0xEF10+n</c>.</summary>
    public static byte[] ExtraData(int slot, int bandCount) =>
        Bytes.Concat(Bytes.Le32(0x65L + slot), Bytes.Le32(6L + slot), Bytes.Le32(44100), Bytes.Le32(bandCount), Bytes.Of(0, 0));

    /// <summary>
    /// <c>0xE42C+n</c>: the realtime payload without the leading 00, 48 kHz first. Flycc always stores master gain 0;
    /// FlyEQ stores the level-matching gain it also sends live.
    /// </summary>
    public static byte[] CoefficientData(IReadOnlyList<PEQBand> bands, double masterGain = 0.0) =>
        AirohaPEQ.RealtimePayload(bands, masterGain, Rates)[1..];

    /// <summary>Group list: count u16, per group: entry count u16, per entry path u16 + key u16. Null when malformed.</summary>
    public static List<List<GroupEntry>>? ParseGroupList(byte[] d)
    {
        if (d.Length < 2) return null;
        var off = 2;
        var groups = new List<List<GroupEntry>>();
        var count = d.U16(0);
        for (var g = 0; g < count; g++)
        {
            if (off + 2 > d.Length) return null;
            var n = d.U16(off);
            off += 2;
            if (off + 4 * n > d.Length) return null;
            var o = off;
            groups.Add(Enumerable.Range(0, n).Select(i => new GroupEntry(d.U16(o + 4 * i), d.U16(o + 4 * i + 2))).ToList());
            off += 4 * n;
        }
        return off == d.Length ? groups : null;
    }

    /// <summary>The group list with the slot's coefficient key appended (unchanged when it is already there).</summary>
    public static byte[]? GroupListAdding(byte[] current, int addingSlot)
    {
        var groups = ParseGroupList(current);
        if (groups == null) return null;
        var key = Keys(addingSlot).Coef;
        if (groups.Any(g => g.Any(e => e.Key == key))) return current;
        groups.Add([new GroupEntry(0, key)]);
        var parts = new List<byte[]> { Bytes.Le16(groups.Count) };
        foreach (var g in groups)
        {
            parts.Add(Bytes.Le16(g.Count));
            foreach (var e in g) parts.Add(Bytes.Concat(Bytes.Le16(e.Path), Bytes.Le16(e.Key)));
        }
        return Bytes.Concat([.. parts]);
    }

    /// <summary><c>0x0900</c> index (1-based) of the group holding the slot's coefficients, null when it is not in the list.</summary>
    public static int? SelectionIndex(byte[] groupList, int slot)
    {
        var key = Keys(slot).Coef;
        var groups = ParseGroupList(groupList);
        if (groups == null) return null;
        var i = groups.FindIndex(g => g.Any(e => e.Key == key));
        return i < 0 ? null : i + 1;
    }

    // ---- Outgoing guard

    /// <summary>Structure check for the slot frames, mirror of check_slot_frame() in tools/race_cli.py. Null = allowed.</summary>
    internal static string? Check(int id, byte[] d, bool relayed = false)
    {
        switch (id)
        {
            case RaceID.NvkeyPrepare:
                return d.Length == 2 && d.U16(0) is >= 1 and <= 1024 ? null : "invalid length";
            case RaceID.EqCurrent:
                return d.Length == 2 && d[0] == 0 && d[1] == 0 ? null : "invalid";
            case RaceID.EqSelect:
                return !relayed && d.Length == 3 && d[0] == 0 && d[1] == 0 && d[2] is >= 1 and <= 9 ? null : "invalid";
            case RaceID.PeqGroupApply:
                return d.Length == 3 && d[0] == 0 && d.U16(1) - CoefBase is >= 0 and < Count ? null : "invalid";
            case RaceID.Relay:
            {
                if (relayed || d.Length < 8) return "invalid relay";
                var innerBytes = d[2..];
                var inner = RaceFrame.DecodeOrNull(innerBytes);
                if (inner == null || inner.Type != RaceType.Command || !inner.Bytes.SameAs(innerBytes)) return "invalid relay";
                if (inner.Id == RaceID.NvkeyRead && inner.Payload.Length == 4) return null;
                if (inner.Id is not (RaceID.NvkeyWrite or RaceID.NvkeyPrepare or RaceID.PeqGroupApply)) return "relay: command not allowed";
                return Check(inner.Id, inner.Payload, relayed: true);
            }
            case RaceID.NvkeyWrite:
            {
                if (d.Length < 3) return "too short";
                var key = d.U16(0);
                var data = d[2..];
                if (SlotIndex(key, UiBase) != null)
                {
                    var bands = DecodeUI(data);
                    var ok = bands is { Count: > 0 } && UiData(bands).SameAs(data) && IsValid(bands);
                    return ok ? null : "invalid UI data";
                }
                if (SlotIndex(key, ExtraBase) is { } slot)
                    return Enumerable.Range(1, AirohaPEQ.MaxBands).Any(n => data.SameAs(ExtraData(slot, n))) ? null : "invalid extra data";
                if (SlotIndex(key, CoefBase) != null)
                    return OutgoingGuard.CheckRealtimePEQ(Bytes.Concat(Bytes.Of(0), data)) is { } why ? $"invalid coefficients: {why}" : null;
                if (key == GroupList)
                {
                    var groups = ParseGroupList(data);
                    var ok = groups != null && groups.Count is >= 5 and <= 9 && groups.All(g => g.All(e => GroupKeys.Contains(e.Key)));
                    return ok ? null : "invalid group list";
                }
                return $"NVKEY 0x{key:X4} not allowed";
            }
            default:
                return "unknown";
        }
    }

    private static bool IsValid(IReadOnlyList<PEQBand> bands)
    {
        try { AirohaPEQ.Validate(bands); return true; } catch (PEQException) { return false; }
    }

    private static int? SlotIndex(int key, int @base) => key >= @base && key - @base < Count ? key - @base : null;

    internal static long U32(byte[] d, int i) => d[i] | ((long)d[i + 1] << 8) | ((long)d[i + 2] << 16) | ((long)d[i + 3] << 24);
}

/// <summary>What a custom slot on the buds holds.</summary>
public abstract record CustomSlotContent
{
    /// <summary>Not in the group list: nothing was ever saved there.</summary>
    public sealed record Empty : CustomSlotContent;

    /// <summary>Saved, all bands at 0 dB (also what "reset" writes): shown as free.</summary>
    public sealed record Flat : CustomSlotContent;

    public sealed record Bands(IReadOnlyList<PEQBand> Value) : CustomSlotContent
    {
        public bool Equals(Bands? o) => o is not null && o.Value.SequenceEqual(Value);
        public override int GetHashCode() => Value.Count;
    }

    /// <summary>Saved, but the UI data could not be read (another app's layout); still selectable.</summary>
    public sealed record Unknown : CustomSlotContent;

    public bool IsFree => this is Empty or Flat;
}

/// <param name="Index">0…3 ("Customize 1–4").</param>
/// <param name="Selection"><c>0x0900</c> index, null when the slot is not in the group list.</param>
public sealed record CustomSlot(int Index, CustomSlotContent Content, int? Selection);
