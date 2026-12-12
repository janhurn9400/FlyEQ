// Session against the mock buds. Mirror of android/race SessionTest.kt (real time, short delays instead of a test clock).

using Xunit;

namespace FlyEQ.Race.Tests;

public class SessionTests
{
    internal static (BudsSession, MockBuds) Make(Action<MockBuds>? configure = null)
    {
        var buds = new MockBuds(TimeSpan.FromMilliseconds(5)) { SplitReplies = true };
        configure?.Invoke(buds);
        var s = new BudsSession(buds) { KeepAlive = TimeSpan.Zero, RequestTimeout = TimeSpan.FromMilliseconds(400) };
        return (s, buds);
    }

    private static bool Sent(MockBuds buds, string hex) => buds.Written.Any(w => w.SameAs(Fixtures.Hex(hex)));

    internal static async Task Eventually(Func<bool> condition, int ms = 3000)
    {
        for (var t = 0; t < ms && !condition(); t += 20) await Task.Delay(20);
        Assert.True(condition());
    }

    [Fact]
    public async Task RefreshReadsChipBatteryAndSettings()
    {
        var (s, buds) = Make();
        await s.Refresh();
        var st = s.State;
        Assert.Equal(100, st.Battery!.Right.Percent);
        Assert.Equal(95, st.Battery.Left.Percent);
        Assert.True(st.Battery.Left.Charging);
        Assert.Equal(NoiseControl.Anc, st.NoiseControl);
        Assert.Equal(EQPreset.UltraBass, st.EqPreset);
        Assert.Equal("AB1571AM", st.Chip!.ShortName);
        Assert.Equal(WriteAccess.Verified, st.WriteAccess);
        Assert.Contains(buds.Written, w => w.SameAs(FlyccCommand.RequestInfo()));
    }

    [Fact]
    public async Task SetNoiseControlSendsFlyccBytesAndVerifies()
    {
        var (s, buds) = Make();
        await s.SetNoiseControl(NoiseControl.Transparency);
        Assert.True(Sent(buds, "055a070000210f09000003"));
        Assert.Equal(NoiseControl.Transparency, s.State.NoiseControl);
    }

    [Fact]
    public async Task SetEQPresetVerifiesIndex10()
    {
        var (s, buds) = Make();
        await s.SetEQPreset(EQPreset.PureVoice);
        Assert.True(Sent(buds, "055a070000210f0a000001"));
        Assert.Equal(EQPreset.PureVoice, s.State.EqPreset);
        Assert.Equal(0x51, s.State.Settings!.Byte(10));
    }

    [Fact]
    public async Task ReportsWhenSettingIsNotApplied()
    {
        var (s, _) = Make(b => b.IgnoreSets = true);
        await Assert.ThrowsAsync<BudsVerificationException>(() => s.SetNoiseControl(NoiseControl.Off));
    }

    [Fact]
    public async Task TimesOutWhenBudsAreSilent()
    {
        var (s, _) = Make(b => b.Silent = true);
        await Assert.ThrowsAsync<BudsTimeoutException>(() => s.ReadSettings());
    }

    [Fact]
    public async Task SilentBudsAreReportedAndRecover()
    {
        var (s, buds) = Make(b => b.Silent = true);
        var connected = 0;
        s.OnConnected = () => Interlocked.Increment(ref connected);
        await Eventually(() => s.State.IsSilent, 6000);
        Assert.Equal(0, connected);
        // The other device lets go: the next answer ends the silence and everything is read.
        buds.Silent = false;
        buds.Push(Fixtures.Hex("0d005e5fe385"));
        await Eventually(() => !s.State.IsSilent && s.State.Settings != null && connected == 1);
    }

    [Fact]
    public async Task AnsweringBudsAreNotSilent()
    {
        var (s, _) = Make();
        await Eventually(() => s.State.Settings != null);
        Assert.False(s.State.IsSilent);
    }

    [Fact]
    public async Task UnverifiedChipStaysReadOnlyUnlessFlyccLayout()
    {
        var (s, buds) = Make(b => { b.ChipName = "AB1565_X"; b.Settings = Fixtures.Hex("0a0100"); });
        try { await s.Refresh(); } catch (BudsException) { }
        Assert.Equal(WriteAccess.ReadOnly, s.State.WriteAccess);
        await Assert.ThrowsAsync<BudsUnverifiedChipException>(() => s.SetNoiseControl(NoiseControl.Off));
        Assert.DoesNotContain(buds.Written, w => RaceFrame.Decode(w).Payload is { Length: 5 } p && p[0] == VendorSub.Set);
    }

    [Fact]
    public async Task CustomEQIsSentAndAPresetReplacesIt()
    {
        var (s, buds) = Make();
        await s.Refresh();
        await s.SetCustomEQ([new PEQBand(100.0, 9.0, 0.7)]);
        Assert.Equal(FlyccCommand.RealtimePEQ([new PEQBand(100.0, 9.0, 0.7)]), buds.Written[^1]);
        Assert.Single(s.State.CustomEQ!);
        // same preset as before: switches via a neighbour so the firmware reloads the curve
        await s.SetEQPreset(EQPreset.UltraBass);
        Assert.True(Sent(buds, "055a070000210f0a000000"));
        Assert.True(Sent(buds, "055a070000210f0a000004"));
        Assert.Null(s.State.CustomEQ);
    }

    [Fact]
    public async Task PushFromTheBudRereadsSettings()
    {
        var (s, buds) = Make();
        await s.Refresh();
        buds.SetOnBud(DeviceSettings.NoiseControlIndex, 1);
        buds.Push(Bytes.Of(0x0D, 0x08, 0x01));
        await Eventually(() => s.State.NoiseControl == NoiseControl.Off);
    }

    [Fact]
    public async Task DisconnectFailsPendingRequestsAndForgetsChip()
    {
        var (s, buds) = Make();
        await s.Refresh();
        buds.Disconnect();
        Assert.False(s.State.IsReady);
        Assert.Null(s.State.Chip);
        await Assert.ThrowsAsync<BudsNotConnectedException>(() => s.ReadSettings());
    }

    [Fact]
    public async Task SaveSelectAndResetSlotOnBothBuds()
    {
        var (s, buds) = Make();
        await s.Refresh();
        var slots = await s.ReadSlots();
        Assert.All(slots, x => Assert.IsType<CustomSlotContent.Empty>(x.Content));

        List<PEQBand> bands = [new PEQBand(100.0, 6.0, 1.0), new PEQBand(3000.0, -2.5, 2.0)];
        await s.SaveSlot(1, bands, masterGain: -3.0);
        var saved = s.State.CustomSlots!.First(x => x.Index == 1);
        Assert.Equal(new CustomSlotContent.Bands(bands), saved.Content);
        Assert.Equal(6, saved.Selection);
        Assert.Equal(6, s.State.EqSelection);
        Assert.Null(s.State.EqPreset);
        // Partner first (relay), every NVKEY read back from both buds.
        Assert.Contains(buds.Written, w => RaceFrame.DecodeOrNull(w)?.Id == RaceID.Relay);
        Assert.Equal(0x65, s.State.Settings!.Byte(10)); // 6 groups, group 6 selected

        await s.SetEQPreset(EQPreset.HiFi);
        Assert.Equal(0x63, s.State.Settings!.Byte(10));
        await s.SelectSlot(1);
        Assert.Equal(6, s.State.EqSelection);

        await s.SetEQPreset(EQPreset.HiFi);
        await s.ResetSlot(1);
        Assert.IsType<CustomSlotContent.Flat>(s.State.CustomSlots!.First(x => x.Index == 1).Content);
        Assert.Equal(EQPreset.HiFi, s.State.EqPreset); // reset keeps the selection
    }

    [Fact]
    public async Task SaveSlotWithOneBud()
    {
        var (s, buds) = Make(b => b.Single = true);
        await s.Refresh();
        await s.ReadSlots();
        await s.SaveSlot(0, PEQSlots.FlatBands.Select(b => b with { Gain = 2.0 }).ToList());
        Assert.DoesNotContain(buds.Written, w => RaceFrame.DecodeOrNull(w)?.Id == RaceID.Relay);
        Assert.Equal(6, s.State.EqSelection);
    }

    [Fact]
    public async Task EveryFrameSentPassedTheGuard()
    {
        var (s, buds) = Make();
        await s.Refresh();
        await s.SetCustomEQ(PEQSlots.FlatBands);
        await s.ReadStockCurveData(EQPreset.SlEq);
        Assert.All(buds.Written, f => Assert.True(OutgoingGuard.Check(f).Allowed));
    }
}

/// <summary>Max V3 TB (AB1562E): factory tunings from the old-layout keys, live EQ once the model unlocks it (shared fixture).</summary>
public class OldLayoutSessionTests
{
    [Fact]
    public async Task ReadsFactoryTuningsAndUnlocksLiveEQ()
    {
        var fixture = Fixtures.Json("stock-presets-ab1562e.json");
        var keys = fixture["nvkeys"]!.AsObject().ToDictionary(e => Convert.ToInt32(e.Key[2..], 16), e => Fixtures.Hex(e.Value!.GetValue<string>()));
        var buds = new MockBuds(TimeSpan.FromMilliseconds(5), "AB1562E", keys) { Settings = Fixtures.Hex(fixture.Str("settings")) };
        var s = new BudsSession(buds) { KeepAlive = TimeSpan.Zero, RequestTimeout = TimeSpan.FromMilliseconds(400) };
        await s.Refresh();
        Assert.Equal(WriteAccess.Experimental, s.State.WriteAccess);
        Assert.False(s.State.AllowsCustomEQ);
        s.SetLiveEQUnlocked(true);
        Assert.True(s.State.AllowsCustomEQ);

        foreach (var o in fixture.Objects("presets"))
        {
            var curve = await s.ReadStockCurve(Flycc.EQPresetOf(int.Parse(o["index"]!.ToString()))!.Value);
            Assert.Equal(int.Parse(o["stages"]!.ToString()), curve.Stages.Count);
            Assert.Equal(StockCurve.Parse(keys[Convert.ToInt32(o.Str("nvkey")[2..], 16)]), curve);
        }
        // Only the three presets the settings announce.
        await Assert.ThrowsAsync<BudsRejectedException>(() => s.ReadStockCurve(EQPreset.HiFi));
        // Ultra Bass lifts the low end most, Pure Voice leans towards the presence range.
        double[] f = [32.0, 2000.0];
        var bass = (await s.ReadStockCurve(EQPreset.PureVoice)).ResponseDB(f);
        var voice = (await s.ReadStockCurve(EQPreset.ElectricSound)).ResponseDB(f);
        Assert.True(bass[0] > voice[0] && voice[1] - voice[0] > bass[1] - bass[0]);

        await s.SetCustomEQ([new PEQBand(80.0, 9.0, 0.8)], masterGain: -6.0);
        // Slots stay locked: other keys on this layout.
        await Assert.ThrowsAsync<BudsUnverifiedChipException>(() => s.SaveSlot(1, [new PEQBand(80.0, 9.0, 0.8)]));
    }
}
