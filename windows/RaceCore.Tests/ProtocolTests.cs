// Shared test vectors (shared/fixtures/), the same files the Python CLI, RaceKit and android/race use.
// Mirror of android/race ProtocolTest.kt.

using System.Text.Json.Nodes;
using Xunit;

namespace FlyEQ.Race.Tests;

public static class Fixtures
{
    /// <summary>shared/fixtures, found by walking up from the test binaries (or FLYEQ_FIXTURES).</summary>
    public static readonly string Dir = Find();

    private static string Find()
    {
        var env = Environment.GetEnvironmentVariable("FLYEQ_FIXTURES");
        if (!string.IsNullOrEmpty(env)) return env;
        for (var d = new DirectoryInfo(AppContext.BaseDirectory); d != null; d = d.Parent)
        {
            var candidate = Path.Combine(d.FullName, "shared", "fixtures");
            if (Directory.Exists(candidate)) return candidate;
        }
        throw new DirectoryNotFoundException("shared/fixtures not found; set FLYEQ_FIXTURES");
    }

    public static JsonObject Json(string name) => JsonNode.Parse(File.ReadAllText(Path.Combine(Dir, name)))!.AsObject();

    public static readonly Lazy<JsonObject> Flycc = new(() => Json("flycc-ios-2026-12-03.json"));

    public static byte[] Hex(string s) => Bytes.FromHex(s)!;

    public static string Str(this JsonNode n, string k) => n[k]!.GetValue<string>();

    public static IEnumerable<JsonObject> Objects(this JsonNode n, string k) => n[k]!.AsArray().Select(x => x!.AsObject());
}

public class FramingTests
{
    private readonly List<JsonObject> _frames = Fixtures.Flycc.Value.Objects("frames").ToList();

    [Fact]
    public void DecodesAndReencodesEveryCapturedFrame()
    {
        foreach (var f in _frames)
        {
            var raw = Fixtures.Hex(f.Str("hex"));
            var p = RaceFrame.Decode(raw);
            Assert.Equal(Fixtures.Hex(f.Str("payload")), p.Payload);
            Assert.Equal(f.Str("id"), $"0x{p.Id:X4}");
            Assert.Equal(f.Str("type"), p.Type.ShortName());
            Assert.Equal(raw, p.Bytes);
        }
    }

    [Fact]
    public void ReassemblesSplitAndPackedFrames()
    {
        var a = Fixtures.Hex(_frames[1].Str("hex"));
        var b = Fixtures.Hex(_frames[3].Str("hex"));
        var all = Bytes.Concat(a, b);
        var s = new RaceStream();
        var items = s.Feed(all[..5]).Concat(s.Feed(all[5..(a.Length + 3)])).Concat(s.Feed(all[(a.Length + 3)..])).ToList();
        Assert.Equal(2, items.Count);
        Assert.All(items, i => Assert.IsType<StreamItem.Packet>(i));
    }

    [Fact]
    public void FlushesIncompleteFrameOnNewHeader()
    {
        var s = new RaceStream();
        var a = RaceFrame.Encode(RaceType.Response, 0x2100, new byte[30]);
        var items = s.Feed(a[..10]).Concat(s.Feed(RaceFrame.Encode(RaceType.Response, 0x2100, Bytes.Of(0x0D, 0x04, 0x00)))).ToList();
        Assert.Equal(2, items.Count);
        Assert.IsType<StreamItem.Incomplete>(items[0]);
        Assert.IsType<StreamItem.Packet>(items[1]);
    }

    [Fact]
    public void RejectsGarbage()
    {
        Assert.Null(RaceFrame.DecodeOrNull(Bytes.Of(1, 2, 3)));
        var e = Assert.Throws<LengthMismatchException>(() => RaceFrame.Decode(Bytes.Concat(FlyccCommand.RequestSettings(), Bytes.Of(0))));
        Assert.Equal((3, 4), (e.Header, e.Actual));
    }
}

public class FlyccTests
{
    private readonly JsonObject _f = Fixtures.Flycc.Value;

    [Fact]
    public void ReadRequestsMatchFlycc()
    {
        var reads = _f.Objects("readRequests").ToList();
        Assert.Equal(Fixtures.Hex(reads[0].Str("hex")), FlyccCommand.RequestInfo());
        Assert.Equal(Fixtures.Hex(reads[1].Str("hex")), FlyccCommand.RequestSettings());
        Assert.Equal(Fixtures.Hex(reads[2].Str("hex")), FlyccCommand.RequestNVKey(0x1002));
    }

    [Fact]
    public void SetCommandsMatchFlycc()
    {
        foreach (var c in _f.Objects("setSetting"))
        {
            var setting = c["setting"]!.GetValue<int>();
            var value = c["value"]!.GetValue<int>();
            Assert.Equal(Fixtures.Hex(c.Str("hex")), FlyccCommand.Set(setting, value));
            if (setting == SettingID.NoiseControl) Assert.Equal(Fixtures.Hex(c.Str("hex")), FlyccCommand.Set(Flycc.NoiseControlOf(value)!.Value));
            if (setting == SettingID.EqPreset) Assert.Equal(Fixtures.Hex(c.Str("hex")), FlyccCommand.Set(Flycc.EQPresetOf(value)!.Value));
        }
    }

    [Fact]
    public void DecodesBatteryPush()
    {
        foreach (var s in _f.Objects("statusPush"))
        {
            var msg = FlyccMessage.Of(RaceFrame.Decode(Fixtures.Hex(s.Str("hex"))));
            var b = Assert.IsType<FlyccMessage.BatteryMsg>(msg).Battery;
            var e = s["expect"]!;
            Assert.Equal(e["leftPercent"]!.GetValue<int>(), b.Left.Percent);
            Assert.Equal(e["rightPercent"]!.GetValue<int>(), b.Right.Percent);
            Assert.Equal(e["leftCharging"]!.GetValue<bool>(), b.Left.Charging);
            Assert.Equal(Level.FromByte(e["caseRaw"]!.GetValue<int>()), b.Case);
            Assert.Equal(e["lidOpen"]!.GetValue<bool>(), b.LidOpen);
        }
    }

    [Fact]
    public void DecodesLiveSettings()
    {
        // live 2026-12-03 21:56: ANC, Traffic, Ultra Bass
        const string live = "055b290000210a0100000201020201025400010101010164642001000100000000ffffff01ffff0100ffff00ff";
        var s = Assert.IsType<FlyccMessage.Settings>(FlyccMessage.Of(RaceFrame.Decode(Fixtures.Hex(live)))).Value;
        Assert.Equal(NoiseControl.Anc, s.NoiseControl);
        Assert.Equal(ANCFilter.Traffic, s.AncFilter);
        Assert.Equal(EQPreset.UltraBass, s.EqPreset);
        var pureVoice = s.With(10, 0x51);
        Assert.Equal(EQPreset.PureVoice, pureVoice.EqPreset);
        Assert.Equal([new DeviceSettings.Change(10, 0x54, 0x51)], s.Diff(pureVoice));
        Assert.True(s.LooksLikeFlycc);
    }

    [Fact]
    public void DecodesAcksPushesAndInfo()
    {
        Assert.Equal(new FlyccMessage.SetAck(9, true), FlyccMessage.Of(RaceFrame.Decode(Fixtures.Hex("055b070000210f0901 0000"))));
        Assert.Equal(new FlyccMessage.NoiseControlChanged(NoiseControl.Off), FlyccMessage.Of(RaceFrame.Decode(Fixtures.Hex("055b050000210d0801"))));
        Assert.Equal(new FlyccMessage.StatusEvent(4), FlyccMessage.Of(RaceFrame.Decode(Fixtures.Hex("055b050000210d0400"))));
        var info = Assert.IsType<FlyccMessage.Info>(FlyccMessage.Of(RaceFrame.Decode(Fixtures.Hex("055b0f0000210991ad63632178 1b0064644b85"))));
        var b = FlyccMessage.BatteryFromInfo(info.Data)!;
        Assert.True(b.Left.Percent == 100 && b.Right.Percent == 100 && b.Case.Percent == 75 && b.LidOpen);
    }

    [Fact]
    public void FirmwareVersionFromNVKey()
    {
        var fr = _f.Objects("frames").First(x => x.Str("dir") == "RX" && x.Str("payload").StartsWith("0d00563331"));
        var v = Assert.IsType<FlyccMessage.NvkeyValue>(FlyccMessage.Of(RaceFrame.Decode(Fixtures.Hex(fr.Str("hex"))))).Value;
        Assert.Equal("V310.1.705.59", System.Text.Encoding.ASCII.GetString(v));
    }
}

public class GuardTests
{
    private readonly JsonObject _f = Fixtures.Flycc.Value;

    [Fact]
    public void AllowsReadRequests()
    {
        foreach (var r in _f.Objects("readRequests")) Assert.True(OutgoingGuard.Check(Fixtures.Hex(r.Str("hex"))).Allowed, r.Str("command"));
    }

    [Fact]
    public void AllowsOnlyApprovedWrites()
    {
        foreach (var c in _f.Objects("setSetting"))
        {
            var expected = OutgoingGuard.ApprovedSettings.ContainsKey(c["setting"]!.GetValue<int>());
            Assert.Equal(expected, OutgoingGuard.Check(Fixtures.Hex(c.Str("hex"))).Allowed);
        }
        foreach (var n in Flycc.NoiseModes) Assert.True(OutgoingGuard.Check(FlyccCommand.Set(n)).Allowed);
        foreach (var p in Flycc.Presets) Assert.True(OutgoingGuard.Check(FlyccCommand.Set(p)).Allowed);
        foreach (var o in Flycc.Options) Assert.True(OutgoingGuard.IsApproved(o), o.ToString());
    }

    [Fact]
    public void BlocksEverythingElse()
    {
        byte[][] bad =
        [
            FlyccCommand.Set(0x09, 5),
            FlyccCommand.Set(0x0A, 5),
            FlyccCommand.Set(0x01, 2), // wear detection: bad value
            FlyccCommand.Set(0x30, 1), // unknown id
            RaceFrame.Encode(RaceType.Command, 0x0A01, Bytes.Of(0x03, 0xF2, 0x41)),
            RaceFrame.Encode(RaceType.Command, 0x2100, Bytes.Of(0x0F, 0x09, 0, 0, 2, 0)),
            RaceFrame.Encode(RaceType.Response, 0x2100, Bytes.Of(0x0A)),
            Bytes.Of(1, 2, 3),
        ];
        foreach (var b in bad) Assert.False(OutgoingGuard.Check(b).Allowed, b.Hex());
    }
}

public class PEQLibraryTests
{
    [Fact]
    public void CoefficientsMatchTheLibraryBitForBit()
    {
        var cases = Fixtures.Json("airoha-peq-vectors.json").Objects("cases").ToList();
        Assert.True(cases.Count >= 30);
        for (var i = 0; i < cases.Count; i++)
        {
            var c = cases[i];
            var bands = c["bands"]!.AsArray().Select(b => b!.AsArray().Select(x => x!.GetValue<double>()).ToArray())
                .Select(v => (v[0], v[1], v[2])).ToList();
            var (code, shorts) = AirohaPEQ.Coefficients(c["fs"]!.GetValue<double>(), bands, c["master"]!.GetValue<double>());
            Assert.True(c["code"]!.GetValue<int>() == code, $"case {i}: code {code}");
            var expected = c["shorts"]?.AsArray().Select(x => (short)x!.GetValue<int>()).ToArray();
            Assert.True((expected == null) == (shorts == null), $"case {i}");
            if (expected != null) Assert.True(expected.SequenceEqual(shorts!), $"case {i}: {string.Join(",", shorts!)} != {string.Join(",", expected)}");
        }
    }

    /// <summary>The exact frame verified on the buds on 2026-12-03 (race_cli.py peq-realtime, docs/protocol.md).</summary>
    [Fact]
    public void BuildsTheFrameVerifiedOnTheBuds()
    {
        var frame = FlyccCommand.RealtimePEQ([new PEQBand(100.0, 9.0, 0.7)]);
        Assert.Equal(
            "05 5A 43 00 03 0E 00 02 00 00 00 01 00 0D 00 01 00 90 6B 00 22 41 96 00 26 F3 67 00 11 C8 80 00 BE 75 7E 00 21 CF 04 00 E9 02 00 0D 00 01 00 90 6B 00 22 1B 96 00 BA 3D 68 00 0F B8 80 00 46 95 7E 00 09 CE 04 00 D5",
            frame.Hex());
    }

    [Fact]
    public void RejectsValuesOutsideTheLimits()
    {
        List<PEQBand>[] bad =
        [
            [],
            [new PEQBand(100.0, 13.0, 1.0)],
            [new PEQBand(10.0, 3.0, 1.0)],
            [new PEQBand(100.0, 3.0, 20.0)],
            Enumerable.Repeat(new PEQBand(100.0, 3.0, 1.0), 11).ToList(),
        ];
        foreach (var bands in bad) Assert.ThrowsAny<PEQException>(() => FlyccCommand.RealtimePEQ(bands));
        Assert.ThrowsAny<PEQException>(() => FlyccCommand.RealtimePEQ([new PEQBand(100.0, 3.0, 1.0)], 2.0));
    }

    [Fact]
    public void ClampsIntoRange() => Assert.Equal(new PEQBand(20.0, 12.0, 10.0), new PEQBand(5.0, 20.0, 50.0).Clamped);

    [Fact]
    public void DisplayResponsePeaksAtTheBand()
    {
        var r = AirohaPEQ.ResponseDB([new PEQBand(1000.0, 12.0, 4.0)], [100.0, 1000.0, 6000.0]);
        Assert.Equal(12.0, r[1], 0.01);
        Assert.True(Math.Abs(r[0]) < 0.1 && Math.Abs(r[2]) < 0.1);
    }

    [Fact]
    public void GuardAllowsWellFormedAndRefusesMalformedCurves()
    {
        Assert.True(OutgoingGuard.Check(FlyccCommand.RealtimePEQ([new PEQBand(100.0, 9.0, 0.7)])).Allowed);
        var ten = Enumerable.Range(1, 10).Select(i => new PEQBand(i * 1000.0, 1.0, 1.0)).ToList();
        Assert.True(OutgoingGuard.Check(FlyccCommand.RealtimePEQ(ten)).Allowed);
        var good = AirohaPEQ.RealtimePayload([new PEQBand(100.0, 9.0, 0.7)]);
        var wrongRate = (byte[])good.Clone(); wrongRate[5] = 7;
        var wrongCount = (byte[])good.Clone(); wrongCount[9] = 2;
        foreach (var p in new[] { wrongRate, wrongCount, good[..^1], Bytes.Concat(good, Bytes.Of(0)), Bytes.Concat(Bytes.Of(1), good[1..]) })
            Assert.False(OutgoingGuard.Check(RaceFrame.Encode(RaceType.Command, RaceID.PeqRealtime, p)).Allowed);
        Assert.False(OutgoingGuard.Check(RaceFrame.Encode(RaceType.CommandNoResponse, RaceID.PeqRealtime, good)).Allowed);
    }
}

public class PEQSlotTests
{
    private static readonly Lazy<Dictionary<int, byte[]>> NVKeys = new(() =>
        Fixtures.Json("custom-slots-ab1571.json")["nvkeys"]!.AsObject().ToDictionary(
            e => Convert.ToInt32(e.Key[2..], 16),
            e => Fixtures.Hex(e.Value!.GetValue<string>())[2..])); // strip the length prefix

    private static byte[] Frame(int id, byte[] payload) => RaceFrame.Encode(RaceType.Command, id, payload);

    [Fact]
    public void FlyccSlotsRoundTrip()
    {
        for (var slot = 0; slot <= 1; slot++)
        {
            var k = PEQSlots.Keys(slot);
            var ui = NVKeys.Value[k.Ui];
            var bands = PEQSlots.DecodeUI(ui)!;
            Assert.Equal(ui, PEQSlots.UiData(bands));
            Assert.Equal(NVKeys.Value[k.Extra], PEQSlots.ExtraData(slot, bands.Count));
            Assert.Equal(NVKeys.Value[k.Coef], PEQSlots.CoefficientData(bands));
        }
    }

    [Fact]
    public void EmptySlotsDecodeAsEmpty() => Assert.Null(PEQSlots.DecodeUI(NVKeys.Value[0xEF02]));

    [Fact]
    public void GroupList()
    {
        var list = NVKeys.Value[PEQSlots.GroupList];
        Assert.Equal(7, PEQSlots.ParseGroupList(list)!.Count);
        Assert.Equal(6, PEQSlots.SelectionIndex(list, 0));
        Assert.Equal(7, PEQSlots.SelectionIndex(list, 1));
        Assert.Null(PEQSlots.SelectionIndex(list, 2));
        Assert.Equal(list, PEQSlots.GroupListAdding(list, 1));
        var added = PEQSlots.GroupListAdding(list, 2)!;
        Assert.Equal(8, PEQSlots.SelectionIndex(added, 2));
        Assert.Equal(list.Length + 6, added.Length);
        Assert.Null(PEQSlots.ParseGroupList(list[..^1]));
    }

    [Fact]
    public void GuardAllowsSlotFrames()
    {
        var bands = PEQSlots.FlatBands.Select((b, i) => new PEQBand(b.Frequency, i == 5 ? 4.0 : 0.0, 2.0)).ToList();
        var k = PEQSlots.Keys(3);
        var list = PEQSlots.GroupListAdding(NVKeys.Value[PEQSlots.GroupList], 3)!;
        byte[][] writes =
        [
            Frame(RaceID.NvkeyWrite, Bytes.Concat(Bytes.Le16(k.Ui), PEQSlots.UiData(bands))),
            Frame(RaceID.NvkeyWrite, Bytes.Concat(Bytes.Le16(k.Extra), PEQSlots.ExtraData(3, 10))),
            Frame(RaceID.NvkeyWrite, Bytes.Concat(Bytes.Le16(k.Coef), PEQSlots.CoefficientData(bands))),
            Frame(RaceID.NvkeyWrite, Bytes.Concat(Bytes.Le16(PEQSlots.GroupList), list)),
        ];
        foreach (var w in writes)
        {
            Assert.True(OutgoingGuard.Check(w).Allowed);
            Assert.True(OutgoingGuard.Check(Frame(RaceID.Relay, Bytes.Concat(Bytes.Of(5, 6), w))).Allowed);
        }
        Assert.True(OutgoingGuard.Check(Frame(RaceID.NvkeyPrepare, Bytes.Of(0xB9, 0))).Allowed);
        Assert.True(OutgoingGuard.Check(Frame(RaceID.PeqGroupApply, Bytes.Of(0, 0x2F, 0xE4))).Allowed);
        Assert.True(OutgoingGuard.Check(Frame(RaceID.EqSelect, Bytes.Of(0, 0, 9))).Allowed);
        Assert.True(OutgoingGuard.Check(Frame(RaceID.EqCurrent, Bytes.Of(0, 0))).Allowed);
        Assert.True(OutgoingGuard.Check(Frame(RaceID.Relay, Bytes.Concat(Bytes.Of(5, 6), FlyccCommand.RequestNVKey(0xEF00)))).Allowed);
    }

    [Fact]
    public void GuardRefusesEverythingElse()
    {
        var nv = NVKeys.Value;
        byte[][] bad =
        [
            Frame(RaceID.NvkeyWrite, Bytes.Concat(Bytes.Le16(0xE430), nv[0xE430])), // "slot 5"
            Frame(RaceID.NvkeyWrite, Bytes.Concat(Bytes.Le16(0xE410), nv[0xE42C])), // factory preset
            Frame(RaceID.NvkeyWrite, Bytes.Concat(Bytes.Le16(0xF203), Bytes.Of(0x41, 0x42))), // device name
            Frame(RaceID.NvkeyWrite, Bytes.Concat(Bytes.Le16(0xEF00), Bytes.Of(1, 0, 0, 0))), // truncated UI data
            Frame(RaceID.NvkeyWrite, Bytes.Concat(Bytes.Le16(0xEF10), PEQSlots.ExtraData(1, 10))),
            Frame(RaceID.PeqGroupApply, Bytes.Of(0, 0x30, 0xE4)),
            Frame(RaceID.EqSelect, Bytes.Of(0, 0, 10)),
            Frame(RaceID.NvkeyPrepare, Bytes.Of(0, 0)),
            Frame(RaceID.Relay, Bytes.Concat(Bytes.Of(5, 6), Frame(RaceID.EqSelect, Bytes.Of(0, 0, 6)))),
            Frame(RaceID.Relay, Bytes.Concat(Bytes.Of(5, 6), Frame(RaceID.Relay, Bytes.Concat(Bytes.Of(5, 6), Frame(RaceID.EqCurrent, Bytes.Of(0, 0)))))),
            Frame(RaceID.Relay, Bytes.Concat(Bytes.Of(5, 6), Frame(RaceID.Vendor, Bytes.Of(0x0F, 0x09, 0, 0, 1)))),
        ];
        foreach (var b in bad) Assert.False(OutgoingGuard.Check(b).Allowed, b.Hex());
        var list = (byte[])nv[PEQSlots.GroupList].Clone();
        list[^2] = 0x00; list[^1] = 0xF0;
        Assert.False(OutgoingGuard.Check(Frame(RaceID.NvkeyWrite, Bytes.Concat(Bytes.Le16(PEQSlots.GroupList), list))).Allowed);
        Assert.NotNull(PEQSlots.Check(RaceID.EqSelect, Bytes.Of(0, 0, 6), relayed: true));
    }
}

/// <summary>shared/fixtures/status-pushes.json: status pushes of several chips, as received.</summary>
public class StatusPushTests
{
    [Fact]
    public void DecodesEveryPush()
    {
        foreach (var p in Fixtures.Json("status-pushes.json").Objects("pushes"))
        {
            var source = p.Str("source");
            var msg = FlyccMessage.Of(RaceFrame.Decode(Fixtures.Hex(p.Str("hex"))));
            var e = p["expect"]!.AsObject();
            if (e.ContainsKey("noise"))
                Assert.Equal(new FlyccMessage.NoiseControlChanged(Flycc.NoiseControlOf(e["noise"]!.GetValue<int>())!.Value), msg);
            else if (e.ContainsKey("status"))
                Assert.Equal(new FlyccMessage.StatusEvent(e["status"]!.GetValue<int>()), msg);
            else
            {
                var b = Assert.IsType<FlyccMessage.BatteryMsg>(msg).Battery;
                var want = e["battery"]!.AsArray().Select(x => x!.GetValue<int>()).Take(3).ToList();
                Assert.True(want.SequenceEqual([b.Right.Percent, b.Left.Percent, b.Case.Percent]), source);
            }
        }
    }
}

/// <summary>The Max V3 TB (AB1562E) settings answer from a tester's report: shorter, 3 EQ groups.</summary>
public class ShortLayoutTests
{
    [Fact]
    public void MaxCountsAsFlyccWithoutCustomEQ()
    {
        var max = new DeviceSettings(Fixtures.Hex("0A01000002010202010130000101010101" + "4B4B000100010100020005FFFF01"));
        Assert.True(max.LooksLikeFlycc);
        Assert.False(max.HasFullFlyccLayout);
        Assert.Equal(3, max.EqPresetCount);
        Assert.Equal(EQPreset.SlEq, max.EqPreset);
        Assert.Null(max.Value(BudsOption.ConversationAwareness));
    }
}
