// Factory tuning, the fit on top of it, custom EQ modes and the model table. Mirror of android/race
// StockTuningTest.kt, CustomEQTest.kt and CloneModelsTest.kt.

using System.Text.Json.Nodes;
using Xunit;

namespace FlyEQ.Race.Tests;

/// <summary>Factory tuning read from the real buds (shared/fixtures/stock-presets-ab1571.json) and the fit on top of it.</summary>
public class StockTuningTests
{
    private static readonly Lazy<List<JsonObject>> Presets = new(() => Fixtures.Json("stock-presets-ab1571.json").Objects("presets").ToList());

    private static StockCurve Curve(int i) => StockCurve.Parse(Fixtures.Hex(Presets.Value[i].Str("payload")))!;

    [Fact]
    public void ParsesAllPresets()
    {
        Assert.Equal([10, 10, 9, 7, 2], Enumerable.Range(0, 5).Select(i => Curve(i).Stages.Count));
        Assert.Equal(48000.0, Curve(0).SampleRate);
        Assert.True(Math.Abs(20 * Math.Log10(Curve(0).Gain) - -4.0) < 0.1);
    }

    [Fact]
    public void DemoBudsCarryTheSameCurves()
    {
        for (var i = 0; i < 5; i++) Assert.Equal(Curve(i), StockCurve.Parse(DemoStock.NVKeys[0xE410 + i]));
    }

    [Fact]
    public void SlEQShape()
    {
        // SL EQ cuts bass/low mids against the treble by about 10 dB (decoded on 2026-12-04).
        var r = Curve(0).ResponseDB([200.0, 10000.0]);
        Assert.True(r[1] - r[0] > 9 && r[1] - r[0] < 13);
    }

    [Fact]
    public void RejectsGarbage()
    {
        Assert.Null(StockCurve.Parse(Bytes.Of(0, 0, 0)));
        Assert.Null(StockCurve.Parse(Bytes.Of(1, 0, 0, 0, 2, 0, 50, 0)));
    }

    [Fact]
    public void FitsFactoryTuning()
    {
        for (var i = 0; i < 5; i++)
        {
            var target = Curve(i).ResponseDB(PEQFit.Grid);
            var bands = PEQFit.Fit(target, 10);
            Assert.Equal(10, bands.Count);
            Assert.True(PEQFit.RmsError(bands, target) < 0.6, $"Preset {i}");
            AirohaPEQ.Validate(bands);
        }
    }

    [Fact]
    public void TunedWithUserCurveIsSendableAndLevelMatched()
    {
        double[] gains = [5.0, 5.0, 3.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
        var user = PEQSlots.FlatBands.Select((b, i) => new PEQBand(b.Frequency, gains[i], 1.4)).ToList();
        var @base = Curve(0);
        var bands = PEQFit.Tuned(@base, user);
        var target = PEQFit.TargetDB(@base, user);
        Assert.True(PEQFit.RmsError(bands, target) < 0.8);
        Assert.True(OutgoingGuard.Check(FlyccCommand.RealtimePEQ(bands)).Allowed);
        var again = PEQFit.Tuned(@base, user, warmStart: bands);
        Assert.True(PEQFit.RmsError(again, target) < 0.8);
        var master = PEQFit.LevelMatchedMaster(bands, target);
        Assert.InRange(master, AirohaPEQ.MasterMin, AirohaPEQ.MasterMax);
    }

    /// <summary>An unchanged custom EQ plays like its preset: shape and level within 0.5 dB (docs/protocol.md, "Custom EQ level").</summary>
    [Fact]
    public void UnchangedCustomEQMatchesItsPreset()
    {
        for (var i = 0; i < 5; i++)
        {
            var @base = Curve(i);
            var bands = PEQFit.Tuned(@base, PEQSlots.FlatBands);
            var target = PEQFit.TargetDB(@base, PEQSlots.FlatBands);
            var master = PEQFit.LevelMatchedMaster(bands, target);
            var payload = AirohaPEQ.RealtimePayload(bands, master);
            var sent = StockCurve.Parse(payload[1..])!.ResponseDB(PEQFit.Grid);
            var mid = Enumerable.Range(0, PEQFit.Grid.Length).Where(k => PEQFit.Grid[k] >= 100.0 && PEQFit.Grid[k] <= 10000.0).ToList();
            var level = mid.Sum(k => sent[k] - target[k]) / mid.Count;
            Assert.True(Math.Abs(level) < 0.5, $"Preset {i} level {level}");
        }
    }
}

public class CustomEQTests
{
    [Fact]
    public void ToneBandsAreGraphicAndFitBack()
    {
        foreach (var t in new List<double>[] { [0.0, 0.0, 0.0], [5.0, -2.0, 3.0], [-6.0, 6.0, -6.0] })
        {
            var b = ToneEQ.Bands(t);
            Assert.True(GraphicEQ.Matches(b));
            // Rounding makes the fit ambiguous (hence the stored tone values); it lands within 1 dB.
            foreach (var (f, x) in ToneEQ.Fit(b).Zip(t)) Assert.InRange(f, x - 1.0, x + 1.0);
        }
    }

    [Fact]
    public void NewIsFlatBasic()
    {
        var eq = CustomEQ.New("A", EQPreset.HiFi);
        Assert.Equal(EQMode.Basic, eq.Mode);
        Assert.All(eq.Bands, b => Assert.Equal(0.0, b.Gain));
        Assert.Equal(eq, eq.Sanitized);
    }

    [Fact]
    public void ModeSwitches()
    {
        var basic = CustomEQ.New("A").WithTone(0, 4.4);
        Assert.Equal(4.0, basic.Tone[0]);
        Assert.True(basic.SwitchIsLossless(EQMode.Graphic));
        var graphic = basic.WithMode(EQMode.Graphic);
        Assert.Equal(basic.Bands, graphic.Bands);
        Assert.Equal(basic.Tone, graphic.WithMode(EQMode.Basic).Tone);

        var para = graphic.WithMode(EQMode.Parametric) with { Bands = [new PEQBand(1000.0, 6.0, 2.0)] };
        Assert.False(para.SwitchIsLossless(EQMode.Graphic));
        var back = para.WithMode(EQMode.Graphic);
        Assert.True(GraphicEQ.Matches(back.Bands));
        Assert.True(back.Bands[5].Gain > 3); // 1 kHz carries the boost
    }

    [Fact]
    public void SanitizeClampsAndFixesMode()
    {
        var wild = new CustomEQ { Name = "X", Bands = Enumerable.Repeat(new PEQBand(10.0, 40.0, 50.0), 14).ToList(), Mode = EQMode.Basic, Tone = [9.0] };
        var s = wild.Sanitized;
        Assert.Equal(AirohaPEQ.MaxBands, s.Bands.Count);
        Assert.Equal(EQMode.Parametric, s.Mode);
        Assert.Equal([6.0, 0.0, 0.0], s.Tone);
        AirohaPEQ.Validate(s.Bands);
    }

    [Fact]
    public void NextBandFillsWidestGap() => Assert.True(CustomEQ.NextBand([new PEQBand(100.0, 0.0, 1.0)]).Frequency > 1000);
}

/// <summary>The community model table, same as RaceKit and android/race (shared/fixtures/clone-models.json).</summary>
public class CloneModelsTests
{
    [Fact]
    public void TableMatchesFixture()
    {
        var models = Fixtures.Json("clone-models.json")["models"]!.AsArray();
        Assert.Equal(models.Count, CloneModels.All.Count);
        static List<string>? Strings(JsonNode? n) => n?.AsArray().Select(x => x!.GetValue<string>()).ToList();
        foreach (var (j, m) in models.Zip(CloneModels.All))
        {
            var o = j!.AsObject();
            Assert.Equal(o.Str("id"), m.Id);
            Assert.Equal(o.Str("name"), m.Name);
            Assert.Equal(o.Str("builder"), m.Builder);
            Assert.Equal(o.Str("app"), m.App);
            Assert.Equal(Strings(o["chips"]), m.Chips);
            Assert.Equal(Strings(o["features"]), m.Features);
            Assert.Equal(o["guess"]?.GetValue<string>(), m.Guess);
            Assert.Equal(o["headphones"]?.GetValue<bool>() == true, m.Headphones);
            Assert.Equal(Strings(o["presetNames"]), m.PresetNames);
            Assert.Equal(Strings(o["options"]), m.Options?.Select(x => x.Key()).ToList());
            Assert.Equal(Strings(o["noiseModes"]), m.NoiseModes?.Select(x => x.ToString().ToLowerInvariant()).ToList());
            Assert.Equal(o["liveEQ"]?.GetValue<bool>() == true, m.LiveEQ);
            Assert.Equal(o["firmwareProjects"]?.AsArray().Select(x => x!.GetValue<int>()).ToList() ?? [], m.FirmwareProjects ?? []);
            Assert.Equal(o["firmwareMajor"]?.GetValue<int>(), m.FirmwareMajor);
            Assert.Equal(o["deviceProjects"]?.AsArray().Select(x => x!.GetValue<int>()).ToList() ?? [], m.DeviceProjects ?? []);
        }
        Assert.Equal(CloneModels.All.Count, CloneModels.All.Select(m => m.Id).Distinct().Count());
    }

    [Fact]
    public void DetectFromBuds()
    {
        // The maintainer's buds (AB1571AM, firmware V310.1.705.59) and dduke2's Max (AB1562E, info 09 81 …, no firmware).
        Assert.Equal("tb-pro2-v5.3", CloneModels.Detect("AB1571AM_Earbuds", "V310.1.705.59", null)?.Id);
        Assert.Equal("tb-pro3-v7", CloneModels.Detect("AB1571AM_Earbuds", "V310.1.865.10", null)?.Id);
        byte[] maxInfo = [0x09, 0x81, 0xAF, 0x63, 0x63, 0x05, 0x00, 0x5C, 0x00, 0x4E, 0x5D, 0x00, 0x00];
        Assert.Equal("tb-max-v3", CloneModels.Detect("AB1562E", null, maxInfo)?.Id);
        Assert.Equal("tb-pro2-v5.2", CloneModels.Detect("AB1562AE", "S505_V310.6.505.190", null)?.Id);
        Assert.Equal("tb-pro2-v5.2", CloneModels.Detect("AB1562F", "V130.6.52.29", null)?.Id);
        Assert.Equal("tb-max-v3p", CloneModels.Detect("AB1561M", "V152.6.230.5", null)?.Id);
        Assert.Null(CloneModels.Detect("AB1562F", "V130.6.230.5", null));
        Assert.Null(CloneModels.Detect("AB1571AM", "V310.6.505.190", null));
        Assert.Null(CloneModels.Detect("AB1571AM", "V310.1.999.1", null));
        Assert.Null(CloneModels.Detect("AB1571AM", null, [0x09, 0x91]));
        Assert.Null(CloneModels.Detect(null, "V310.1.705.59", null));
    }

    [Fact]
    public void CandidatesByChipName()
    {
        var ae = CloneModels.Candidates("AB1562AE_Earbuds").Select(m => m.Id).ToList();
        Assert.Contains("tb-pro2-v5.2", ae);
        Assert.Contains("hr-pro2-v5.3", ae);
        Assert.DoesNotContain(CloneModels.Candidates("AB1562AE"), m => m.Id == "tb-pro3-v6"); // 1562E is not 1562AE
        Assert.Equal(["tb-pro3-v7", "tb-pro2-v5.3", "tb-4-v3"], CloneModels.Candidates("ab1571am_earbuds").Select(m => m.Id));
        Assert.Equal("tb-pro2-v5.2", CloneModels.Candidates("AB1562E_Earbuds")[0].Id); // Issue #1
        Assert.Empty(CloneModels.Candidates(null));
        Assert.Empty(CloneModels.Candidates("AB1585"));
        Assert.Equal(6, CloneModels.CandidatesForGuess("huilian").Count);
        Assert.Equal(["jenny-pro3-se"], CloneModels.CandidatesForGuess("xiaobai").Select(m => m.Id));
    }

    [Fact]
    public void ReportEntry()
    {
        Assert.Equal("""{"builder":"HR","id":"hr-pro2-v5.3","name":"Pro 2 V5.3 HR"}""", CloneModels.Report("hr-pro2-v5.3").ToJsonString());
        Assert.Equal("""{"id":"unknown"}""", CloneModels.Report("unknown").ToJsonString());
        Assert.Equal("""{"id":"unknown"}""", CloneModels.Report("not-in-table").ToJsonString());
        Assert.Equal(["eq", "touch"], CloneModels.Model("tb-4-v2")!.Features);
    }
}
