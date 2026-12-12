// Safety gate for everything FlyEQ sends (CLAUDE.md "Hard rules").
// Mirror of android/race OutgoingGuard.kt, RaceKit/OutgoingGuard.swift and check_outgoing() in tools/race_cli.py.
// A write gets in here only after it was tested with the CLI and approved by the user, and it is listed in
// docs/protocol.md under "Approved write commands". Nothing reaches a transport without passing Check.

namespace FlyEQ.Race;

public static class OutgoingGuard
{
    /// <summary>Writes: setting id → allowed values.</summary>
    public static readonly IReadOnlyDictionary<int, HashSet<int>> ApprovedSettings = new Dictionary<int, HashSet<int>>
    {
        [SettingID.NoiseControl] = [1, 2, 3, 4], // approved + verified 2026-12-03
        [SettingID.EqPreset] = [0, 1, 2, 3, 4], // approved + verified 2026-12-03
        // Approved by the user 2026-12-04 without a prior CLI test (commands from Flycc capture / sonabud).
        // The session reads the settings back after every write.
        [SettingID.WearDetection] = [0, 1],
        [SettingID.AncFilter] = [1, 2, 3],
        [SettingID.GameMode] = [0, 1],
        [SettingID.WindNoise] = [0, 1],
        [SettingID.HeadTracking] = [1, 2, 3],
        [SettingID.ConversationAwareness] = [1, 2],
        // Flycc Android capture, approved + verified with the CLI 2026-12-05 (tools/test_new_settings.sh).
        [(int)BudsOption.PressSensitivityLeft] = [.. Flycc.PressSensitivityRange],
        [(int)BudsOption.PressSensitivityRight] = [.. Flycc.PressSensitivityRange],
        [(int)BudsOption.PressTiming] = [.. BudsOption.PressTiming.Values()],
        [(int)BudsOption.WindSensitivity] = [0, 1, 2],
        [(int)BudsOption.EndCall] = [0, 1],
    };

    /// <summary>Whether every value of a further setting may be written (the UI enables its control only then).</summary>
    public static bool IsApproved(BudsOption option) =>
        ApprovedSettings.TryGetValue((int)option, out var allowed) && option.Values().All(allowed.Contains);

    /// <summary>Read only: <c>0x2C83</c> modules from the Airoha SDK (touch, auto power off, in-ear, share mode).</summary>
    private static readonly HashSet<int> MmiReadModules = [0, 1, 2, 12];

    private static readonly HashSet<int> SlotIds =
        [RaceID.NvkeyWrite, RaceID.NvkeyPrepare, RaceID.Relay, RaceID.PeqGroupApply, RaceID.EqSelect, RaceID.EqCurrent];

    public sealed record Verdict(bool Allowed, string Reason);

    public static Verdict Check(byte[] frame)
    {
        var p = RaceFrame.DecodeOrNull(frame);
        if (p == null) return new Verdict(false, $"not a valid RACE frame: {frame.Hex()}");
        if (p.Type != RaceType.Command) return new Verdict(false, "only CMD (0x5A) allowed");
        var d = p.Payload;

        if (p.Id == RaceID.PeqRealtime)
        {
            // approved + verified 2026-12-03 (audible, both buds, frequency/sign checked with test tones)
            var why = CheckRealtimePEQ(d);
            return why != null ? new Verdict(false, $"custom EQ invalid: {why}") : new Verdict(true, "Custom EQ live (approved)");
        }
        if (SlotIds.Contains(p.Id))
        {
            // custom EQ slots: approved + verified with the CLI 2026-12-05 (overwrite slot 1, create free slot 3)
            var why = PEQSlots.Check(p.Id, d);
            return why != null ? new Verdict(false, $"EQ slot: {why}") : new Verdict(true, "EQ slot (approved)");
        }
        if (p.Id == RaceID.Targets && d.Length == 0) return new Verdict(true, "Read targets");
        if (p.Id == RaceID.NvkeyRead && d.Length == 4) return new Verdict(true, "Read NVKEY");
        if (p.Id == RaceID.MmiConfigGet && d.Length == 2 && MmiReadModules.Contains(d.U16(0))) return new Verdict(true, "Read MMI config");
        // Read only, verified with the CLI on AB1571AM 2026-12-08 (protocol.md, "Read-only SDK commands").
        if (p.Id == RaceID.AudioLink && d.Length == 0) return new Verdict(true, "Read audio link");
        if (p.Id == RaceID.BuildInfo && d.Length == 0) return new Verdict(true, "Read build info");
        if (p.Id == RaceID.Vendor && d.Length > 0)
        {
            var sub = d[0];
            if (sub == VendorSub.Settings && d.Length == 1) return new Verdict(true, "Read settings");
            if (sub == VendorSub.Info && d.Length == 7) return new Verdict(true, "Read device info");
            if (sub == VendorSub.Set && d.Length == 5 && d[2] == 0 && d[3] == 0 &&
                ApprovedSettings.TryGetValue(d[1], out var allowed) && allowed.Contains(d[4]))
                return new Verdict(true, $"Setting 0x{d[1]:X2} set (approved)");
        }
        return new Verdict(false, $"not approved: {frame.Hex()}");
    }

    /// <summary>Structure check for <c>0x0E03</c> payloads, mirror of check_peq_realtime() in tools/race_cli.py. Null = allowed.</summary>
    internal static string? CheckRealtimePEQ(byte[] payload)
    {
        var blocks = AirohaPEQ.ParseRealtimePayload(payload);
        if (blocks == null) return "layout";
        var allowedRates = AirohaPEQ.RealtimeRates.Select(r => AirohaPEQ.RateIDs[r]).ToHashSet();
        if (blocks.Count < 1 || blocks.Count > allowedRates.Count) return $"{blocks.Count} blocks";
        var rates = blocks.Select(b => b.RateID).ToList();
        if (rates.Distinct().Count() != rates.Count || !rates.All(allowedRates.Contains)) return $"rates [{string.Join(", ", rates)}]";
        foreach (var b in blocks)
        {
            var n = b.Shorts.Length == 0 ? 0 : (int)b.Shorts[0];
            if (n < 1 || n > AirohaPEQ.MaxBands || b.Shorts.Length != 3 + 10 * n) return $"band count {n}";
        }
        return null;
    }
}
