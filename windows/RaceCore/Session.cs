// State and commands for one pair of buds. Mirror of android/race Session.kt and RaceKit/BudsSession.swift, UI-free.
//
// Threading: transport callbacks may come from any thread. Every state change and the waiter list are guarded by one
// lock; StateChanged and LogAppended fire outside it, on whatever thread made the change (the app marshals them
// onto its UI thread and reads State there).

using System.Text;

namespace FlyEQ.Race;

/// <summary>Byte pipe to the buds: RFCOMM on Windows, a TCP bridge to the Mac, mock buds without Bluetooth.</summary>
public interface IRaceTransport
{
    /// <summary>Called once the link can send, with raw received bytes (may hold partial or several frames), and on loss.</summary>
    void Attach(IRaceTransportListener listener);

    bool IsReady { get; }

    /// <summary>Sends one complete frame. Implementations must refuse frames the guard does not allow.</summary>
    void Write(byte[] frame);
}

public interface IRaceTransportListener
{
    void OnReady();
    void OnData(byte[] bytes);
    void OnDisconnect();
}

public sealed class TransportException(string message) : Exception(message);

public class BudsException(string message) : Exception(message);

public sealed class BudsNotConnectedException() : BudsException("not connected");

public sealed class BudsBlockedException(string reason) : BudsException($"blocked: {reason}")
{
    public string Reason { get; } = reason;
}

public sealed class BudsTimeoutException() : BudsException("no answer");

public sealed class BudsRejectedException() : BudsException("rejected");

public sealed class BudsVerificationException(string what) : BudsException(what);

/// <summary>The buds report a chip the write commands were not verified on; the session stays read only.</summary>
public sealed class BudsUnverifiedChipException(string chip) : BudsException($"chip {chip} not verified")
{
    public string Chip { get; } = chip;
}

/// <summary>What the buds report about themselves (NVKEY <c>0x1002</c> chip name, <c>0xFC06</c> firmware, read only).</summary>
public sealed record ChipInfo(string Name, string? Firmware = null)
{
    public const int NameKey = 0x1002;
    public const int FirmwareKey = 0xFC06;

    /// <summary>Chip families whose write commands were verified on real buds (AB1571AM; Flycc treats AB157x alike).</summary>
    public static readonly IReadOnlyList<string> VerifiedFamilies = ["AB157"];

    /// <summary>Writes are allowed only for a verified family.</summary>
    public bool IsVerified => VerifiedFamilies.Any(f => Name.ToUpperInvariant().StartsWith(f, StringComparison.Ordinal));

    /// <summary>Short form for the UI, e.g. "AB1571AM" from "AB1571AM_Earbuds".</summary>
    public string ShortName => Name.Split('_')[0];

    public static string? Text(byte[] bytes)
    {
        var trimmed = bytes.TakeWhile(b => b != 0).ToArray();
        if (trimmed.Length == 0 || !trimmed.All(b => b is >= 0x20 and <= 0x7E)) return null;
        return Encoding.ASCII.GetString(trimmed);
    }
}

public enum LogDirection { TX, RX, INFO }

public sealed record LogEntry(DateTimeOffset Time, LogDirection Direction, string Text, byte[] Bytes)
{
    public string Id { get; } = Guid.NewGuid().ToString();
}

/// <summary>How far this session may write: verified chip, another chip with the Flycc layout (experimental), or read only.</summary>
public enum WriteAccess { Verified, Experimental, ReadOnly }

public sealed record BudsState
{
    public bool IsReady { get; init; }
    public Battery? Battery { get; init; }
    public DeviceSettings? Settings { get; init; }

    /// <summary>Chip name and firmware, read once per connection before anything is written.</summary>
    public ChipInfo? Chip { get; init; }

    /// <summary>Set when the chip could not be read; writes stay blocked then as well.</summary>
    public bool ChipUnknown { get; init; }

    /// <summary>The custom EQ curve currently on the buds (sent with <c>0x0E03</c>), null while a preset is active.</summary>
    public IReadOnlyList<PEQBand>? CustomEQ { get; init; }

    /// <summary>The four custom EQ slots stored on the buds, null until read on this connection.</summary>
    public IReadOnlyList<CustomSlot>? CustomSlots { get; init; }

    /// <summary>
    /// Connected, but the buds answered nothing since: usually another device (FlyEQ elsewhere, or Flycc) holds their
    /// control channel. Clears itself, and everything is read, as soon as anything arrives.
    /// </summary>
    public bool IsSilent { get; init; }

    /// <summary>Firmware build (<c>0x1E08</c>), read once per connection after the chip.</summary>
    public BuildInfo? BuildInfo { get; init; }

    /// <summary>The audio stream as last read; null while nothing plays or when not answered.</summary>
    public AudioLink? AudioLink { get; init; }

    /// <summary>Set by the app: the model the user picked has its live EQ confirmed (<see cref="CloneModel.LiveEQ"/>).</summary>
    public bool LiveEQUnlocked { get; init; }

    /// <summary>The last <c>0x2100/09</c> info answer (payload from <c>09</c>): byte 1 is Flycc's project id
    /// (<see cref="CloneModels.Detect"/>).</summary>
    public byte[]? DeviceInfo { get; init; }

    public NoiseControl? NoiseControl => Settings?.NoiseControl;
    public EQPreset? EqPreset => Settings?.EqPreset;

    /// <summary>The selected EQ group (1–5 factory presets, 6+ custom slots).</summary>
    public int? EqSelection => Settings?.EqSelection;

    public WriteAccess WriteAccess
    {
        get
        {
            if (Chip == null) return WriteAccess.ReadOnly;
            if (Chip.IsVerified) return WriteAccess.Verified;
            return Settings?.LooksLikeFlycc == true ? WriteAccess.Experimental : WriteAccess.ReadOnly;
        }
    }

    /// <summary>
    /// Custom EQ (<c>0x0E03</c>): verified chips, unverified ones with the full AB1571AM settings layout, or an
    /// experimental chip whose picked model has its live EQ confirmed (e.g. the Max V3 TB).
    /// </summary>
    public bool AllowsCustomEQ =>
        Chip?.IsVerified == true || (Chip != null && Settings?.HasFullFlyccLayout == true) ||
        (WriteAccess == WriteAccess.Experimental && LiveEQUnlocked);
}

/// <summary>One pair of buds.</summary>
public sealed class BudsSession : IRaceTransportListener
{
    /// <summary>Status event <c>0D 06</c>: case lid / case state changed (sonabud).</summary>
    public const int CaseEvent = 0x06;

    private readonly IRaceTransport _transport;
    private readonly object _gate = new();
    private BudsState _state = new();
    private readonly List<LogEntry> _log = [];
    private readonly RaceStream _stream = new();
    private readonly List<Waiter> _waiters = [];
    private readonly SemaphoreSlim _nvkeyLock = new(1, 1);
    private readonly Once _refreshTask = new(), _batteryTask = new(), _chipTask = new();
    private CancellationTokenSource? _keepAlive;
    private bool _heardOnThisLink;
    private bool _buildInfoRead;

    /// <summary>Re-read settings this often while connected (buds go quiet when idle). Zero = off.</summary>
    public TimeSpan KeepAlive { get; set; } = TimeSpan.FromSeconds(30);
    public TimeSpan RequestTimeout { get; set; } = TimeSpan.FromSeconds(3);
    public int LogLimit { get; set; } = 500;

    /// <summary>Called each time the link is ready and the first refresh finished (also after reconnects).</summary>
    public Action? OnConnected { get; set; }

    /// <summary>Fires after every state change. Read <see cref="State"/> for the newest value.</summary>
    public event Action? StateChanged;

    public event Action<LogEntry>? LogAppended;

    private sealed record Waiter(Func<FlyccMessage, bool> Match, TaskCompletionSource<FlyccMessage> Result);

    public BudsSession(IRaceTransport transport)
    {
        _transport = transport;
        transport.Attach(this);
        if (transport.IsReady) _ = Task.Run(LinkReady);
    }

    public BudsState State { get { lock (_gate) return _state; } }

    public IReadOnlyList<LogEntry> Log { get { lock (_gate) return _log.ToList(); } }

    // ---- Transport callbacks

    void IRaceTransportListener.OnReady() => _ = Task.Run(LinkReady);
    void IRaceTransportListener.OnData(byte[] bytes) => Receive(bytes);
    void IRaceTransportListener.OnDisconnect() => LinkLost();

    // ---- Public API

    /// <summary>Reads device info (incl. battery) and all settings, as Flycc does on connect. Concurrent calls share one read.</summary>
    public Task Refresh() => Shared(_refreshTask, async () =>
    {
        await EnsureChip();
        await ReadBattery();
        await ReadSettings();
        await ReadBuildInfoOnce();
    });

    /// <summary>Reads only the device info (battery levels and the case lid). Concurrent calls share one read.</summary>
    public Task ReadBattery() => Shared(_batteryTask, async () =>
    {
        var info = (FlyccMessage.Info)await Request(FlyccCommand.RequestInfo(), m => m is FlyccMessage.Info);
        if (FlyccMessage.BatteryFromInfo(info.Data) is { } b) Update(s => s with { Battery = b });
    });

    public async Task<DeviceSettings> ReadSettings()
    {
        var msg = (FlyccMessage.Settings)await Request(FlyccCommand.RequestSettings(), m => m is FlyccMessage.Settings);
        Update(s => s with { Settings = msg.Value });
        return msg.Value;
    }

    /// <summary>Reads the firmware build once per connection (read only; buds that do not answer it are asked once).</summary>
    private async Task ReadBuildInfoOnce()
    {
        lock (_gate)
        {
            if (_buildInfoRead || _state.Chip == null) return;
            _buildInfoRead = true;
        }
        try
        {
            var msg = (FlyccMessage.Other)await Request(FlyccCommand.RequestBuildInfo(), m => m is FlyccMessage.Other o && o.Packet.Id == RaceID.BuildInfo, TimeSpan.FromMilliseconds(1500));
            Update(s => s with { BuildInfo = BuildInfo.Parse(msg.Packet.Payload) });
        }
        catch (BudsException) { }
    }

    /// <summary>
    /// Reads codec, bit rate and latency of the audio stream (read only). Null while nothing plays (the buds answer
    /// with status 1 then) or when they do not support it.
    /// </summary>
    public async Task<AudioLink?> ReadAudioLink()
    {
        if (!State.IsReady) return null;
        AudioLink? link = null;
        try
        {
            var msg = (FlyccMessage.Other)await Request(FlyccCommand.RequestAudioLink(), m => m is FlyccMessage.Other o && o.Packet.Id == RaceID.AudioLink, TimeSpan.FromMilliseconds(1500));
            link = AudioLink.Parse(msg.Packet.Payload);
        }
        catch (BudsException) { }
        Update(s => s with { AudioLink = link });
        return link;
    }

    /// <summary>Reads the chip once per connection; concurrent callers share one read.</summary>
    private Task EnsureChip()
    {
        var s = State;
        if (s.Chip != null || s.ChipUnknown) return Task.CompletedTask;
        return Shared(_chipTask, ReadChip);
    }

    /// <summary>Reads chip name and firmware (both read only). A failure leaves the session read only.</summary>
    private async Task ReadChip()
    {
        try
        {
            var name = ChipInfo.Text(await ReadNVKey(ChipInfo.NameKey)) ?? throw new BudsRejectedException();
            string? firmware = null;
            try { firmware = ChipInfo.Text(await ReadNVKey(ChipInfo.FirmwareKey)); } catch (BudsException) { }
            var info = new ChipInfo(name, firmware);
            Update(s => s with { Chip = info, ChipUnknown = false });
            Append(LogDirection.INFO, $"Chip {info.Name}, Firmware {info.Firmware ?? "?"}" + (info.IsVerified ? "" : " (not verified)"));
        }
        catch (BudsTimeoutException)
        {
            // No answer (yet): leave it open, the next refresh or write asks again.
            Append(LogDirection.INFO, "Chip not read yet (no answer)");
        }
        catch (BudsNotConnectedException)
        {
            throw;
        }
        catch (Exception)
        {
            Update(s => s with { ChipUnknown = true });
            Append(LogDirection.INFO, "Chip not readable, read only");
        }
    }

    /// <summary>Writes go to a verified chip, or experimentally to another chip whose settings have the Flycc layout.</summary>
    internal async Task CheckWritable()
    {
        await EnsureChip();
        var s = State;
        if (s.Chip == null && !s.ChipUnknown) throw new BudsTimeoutException(); // no answer; not a verdict on the chip
        var chip = s.Chip ?? throw new BudsUnverifiedChipException("unknown");
        if (chip.IsVerified) return;
        if (s.Settings == null) { try { await ReadSettings(); } catch (BudsException) { } }
        if (State.Settings?.LooksLikeFlycc != true) throw new BudsUnverifiedChipException(chip.ShortName);
    }

    /// <summary>Sets noise control and verifies it by reading the settings back.</summary>
    public async Task SetNoiseControl(NoiseControl value)
    {
        await CheckWritable();
        await SetAndVerify(FlyccCommand.Set(value), SettingID.NoiseControl, value.LogName(), s => s.NoiseControl == value);
    }

    /// <summary>
    /// Sets the EQ preset and verifies it by reading the settings back. Replaces an active custom EQ: if the buds
    /// still report the same preset, it switches via a neighbour so the firmware reloads it.
    /// </summary>
    public async Task SetEQPreset(EQPreset value)
    {
        await CheckWritable();
        var s = State;
        var all = Flycc.Presets.Take(s.Chip?.IsVerified == true ? 5 : s.Settings?.EqPresetCount ?? 5).ToList();
        if (!all.Contains(value)) throw new BudsRejectedException();
        if (s.CustomEQ != null && s.Settings?.EqPreset == value)
        {
            var other = all[(all.IndexOf(value) + 1) % all.Count];
            await SetAndVerify(FlyccCommand.Set(other), SettingID.EqPreset, other.DisplayName(), x => x.EqPreset == other);
        }
        await SetAndVerify(FlyccCommand.Set(value), SettingID.EqPreset, value.DisplayName(), x => x.EqPreset == value);
        Update(x => x with { CustomEQ = null });
    }

    /// <summary>Sets a further setting and verifies it by reading back. Refused unless approved in <see cref="OutgoingGuard"/>.</summary>
    public async Task SetOption(BudsOption option, int value)
    {
        await CheckWritable();
        if (!option.Values().Contains(value)) throw new BudsRejectedException();
        // Unverified chips: only settings their answer carries, and only from a value we know, so the old one can
        // always be written back.
        var s = State;
        if (s.Chip?.IsVerified != true && !(s.Settings?.Value(option) is { } v && option.Values().Contains(v))) throw new BudsRejectedException();
        await SetAndVerify(FlyccCommand.Set(option, value), (int)option, $"{option.LogName()} → {value}", x => x.Value(option) == value);
    }

    /// <summary>Sends a custom EQ curve (<c>0x0E03</c>, RAM only, replaces the preset curve) and waits for status 00.</summary>
    public async Task SetCustomEQ(IReadOnlyList<PEQBand> bands, double masterGain = 0.0)
    {
        await CheckWritable();
        if (!State.AllowsCustomEQ) throw new BudsUnverifiedChipException(State.Chip?.ShortName ?? "unknown");
        var frame = await Task.Run(() => FlyccCommand.RealtimePEQ(bands, masterGain));
        var ack = (FlyccMessage.PeqAck)await Request(frame, m => m is FlyccMessage.PeqAck);
        if (!ack.Ok) throw new BudsRejectedException();
        Update(s => s with { CustomEQ = bands.ToList() });
    }

    /// <summary>Reads a preset's factory tuning (NVKEY <c>0xE410 + preset</c>, <c>0x0A00</c>, read only).</summary>
    public async Task<StockCurve> ReadStockCurve(EQPreset preset) =>
        StockCurve.Parse(await ReadStockCurveData(preset)) ?? throw new BudsRejectedException();

    /// <summary>The raw NVKEY value behind <see cref="ReadStockCurve"/> (the app caches it).</summary>
    public async Task<byte[]> ReadStockCurveData(EQPreset preset)
    {
        var s = State;
        int key;
        if (s.Chip?.IsVerified == true || s.Settings?.HasFullFlyccLayout == true)
        {
            key = StockCurve.NvkeyBase + (int)preset;
        }
        else
        {
            // Old layout (Max V3 TB): 0xF233 audio path → group list (0xF234) → 0xF260 + n, presets the buds announce.
            if ((int)preset >= (s.Settings?.EqPresetCount ?? 0)) throw new BudsRejectedException();
            var list = StockCurve.OldLayoutGroupList(await ReadNVKey(StockCurve.OldAudioPathKey)) ?? throw new BudsRejectedException();
            var groups = PEQSlots.ParseGroupList(await ReadNVKey(list)) ?? throw new BudsRejectedException();
            var keys = groups.Select(g => g.FirstOrDefault()?.Key).ToList();
            key = (int)preset < keys.Count && keys[(int)preset] is { } k ? k : throw new BudsRejectedException();
        }
        return await ReadNVKey(key);
    }

    /// <summary>Set by the app from the picked model (<see cref="CloneModel.LiveEQ"/>); kept across reconnects.</summary>
    public void SetLiveEQUnlocked(bool on) => Update(s => s with { LiveEQUnlocked = on });

    /// <summary>Forgets the custom curve marker (after another app or the buds changed the EQ).</summary>
    public void ClearCustomEQ() => Update(s => s with { CustomEQ = null });

    // ---- Custom EQ slots (PeqSlots.cs). Every write goes to the partner bud first (relay 0x0D01), then to the
    // agent, and is read back from both. Approved + verified with the CLI 2026-12-05. Mirror of BudsSession+Slots.swift.

    /// <summary>Reads the four custom slots (group list + UI data, agent only).</summary>
    public async Task<IReadOnlyList<CustomSlot>> ReadSlots()
    {
        var list = await ReadNVKey(PEQSlots.GroupList);
        if (PEQSlots.ParseGroupList(list) == null) throw new BudsRejectedException();
        var slots = new List<CustomSlot>();
        for (var i = 0; i < PEQSlots.Count; i++)
        {
            var selection = PEQSlots.SelectionIndex(list, i);
            CustomSlotContent content = new CustomSlotContent.Empty();
            if (selection != null)
            {
                var bands = PEQSlots.DecodeUI(await ReadNVKey(PEQSlots.Keys(i).Ui));
                content = bands == null || bands.Count == 0 ? new CustomSlotContent.Unknown()
                    : bands.All(b => b.Gain == 0.0) ? new CustomSlotContent.Flat()
                    : new CustomSlotContent.Bands(bands);
            }
            slots.Add(new CustomSlot(i, content, selection));
        }
        Update(s => s with { CustomSlots = slots });
        return slots;
    }

    /// <summary>
    /// Saves bands to a slot like Flycc's "Save" (overwrites it), activates it and verifies on both buds.
    /// With select false the previous selection is restored afterwards (used for resetting a slot).
    /// </summary>
    public async Task SaveSlot(int slot, IReadOnlyList<PEQBand> bands, double masterGain = 0.0, bool select = true)
    {
        await CheckWritable();
        CheckSlotsWritable();
        if (slot < 0 || slot >= PEQSlots.Count) throw new BudsRejectedException();
        AirohaPEQ.Validate(bands);
        var keys = PEQSlots.Keys(slot);
        var coef = await Task.Run(() => PEQSlots.CoefficientData(bands, masterGain));
        var data = new List<(int Key, byte[] Value)>
        {
            (keys.Ui, PEQSlots.UiData(bands)),
            (keys.Extra, PEQSlots.ExtraData(slot, bands.Count)),
            (keys.Coef, coef),
        };
        var previous = await ReadEQSelection();
        var partner = await PartnerAddress();
        var list = await ReadNVKey(PEQSlots.GroupList);
        var newList = PEQSlots.GroupListAdding(list, slot) ?? throw new BudsRejectedException();
        var index = PEQSlots.SelectionIndex(newList, slot) ?? throw new BudsRejectedException();
        if (!newList.SameAs(list))
        {
            if (partner != null && !(await ReadNVKeyVia(PEQSlots.GroupList, partner)).SameAs(list))
                throw new BudsVerificationException("EQ list differs between the buds");
            data.Add((PEQSlots.GroupList, newList));
        }
        foreach (var (key, value) in data) await WriteNVKey(key, value, partner);
        foreach (var (key, value) in data)
        {
            if (!(await ReadNVKey(key)).SameAs(value)) throw new BudsVerificationException($"NVKEY 0x{key:X4} not applied");
            if (partner != null && !(await ReadNVKeyVia(key, partner)).SameAs(value))
                throw new BudsVerificationException($"NVKEY 0x{key:X4} not applied on the second bud");
        }
        await ApplySlot(slot, partner);
        await SelectEQ(index);
        if (!select && previous != null && previous != index) await SelectEQ(previous.Value);
        Update(s => s with { CustomEQ = null });
        await ReadSlots();
    }

    /// <summary>Writes the flat curve: the slot shows as free afterwards.</summary>
    public Task ResetSlot(int slot) => SaveSlot(slot, PEQSlots.FlatBands, select: false);

    /// <summary>
    /// Slots are written only on verified chips: other layouts keep their curves under other keys (the Max V3 TB uses
    /// <c>0xF27C + i, i = 0…3</c>, see docs/protocol.md), so FlyEQ's AB1571AM keys would land in the wrong place.
    /// </summary>
    private void CheckSlotsWritable()
    {
        var chip = State.Chip;
        if (chip?.IsVerified != true) throw new BudsUnverifiedChipException(chip?.ShortName ?? "unknown");
    }

    /// <summary>Activates a saved slot (<c>0x0900</c>, read back with <c>0x0901</c>).</summary>
    public async Task SelectSlot(int slot)
    {
        await CheckWritable();
        CheckSlotsWritable();
        var index = State.CustomSlots?.FirstOrDefault(x => x.Index == slot)?.Selection ?? throw new BudsRejectedException();
        await SelectEQ(index);
        Update(s => s with { CustomEQ = null });
    }

    private async Task<int?> ReadEQSelection()
    {
        var d = await Response(RaceFrame.Encode(RaceType.Command, RaceID.EqCurrent, Bytes.Of(0, 0)));
        return d.Length >= 4 ? d[3] : null;
    }

    private async Task SelectEQ(int index)
    {
        await Response(RaceFrame.Encode(RaceType.Command, RaceID.EqSelect, Bytes.Of(0, 0, index)));
        var now = await ReadEQSelection();
        try { await ReadSettings(); } catch (BudsException) { }
        if (now != index) throw new BudsVerificationException("EQ selection not applied");
    }

    /// <summary>Partner bud address from <c>0x0D00</c> (null when only one bud is connected).</summary>
    private async Task<byte[]?> PartnerAddress()
    {
        var msg = (FlyccMessage.Other)await Request(RaceFrame.Encode(RaceType.Command, RaceID.Targets),
            m => m is FlyccMessage.Other o && o.Packet.Id == RaceID.Targets && o.Packet.Type == RaceType.Response);
        var p = msg.Packet.Payload;
        return p.Length >= 2 ? p[..2] : null;
    }

    private async Task WriteNVKey(int key, byte[] data, byte[]? partner)
    {
        var prep = RaceFrame.Encode(RaceType.Command, RaceID.NvkeyPrepare, Bytes.Le16(data.Length));
        var write = RaceFrame.Encode(RaceType.Command, RaceID.NvkeyWrite, Bytes.Concat(Bytes.Le16(key), data));
        if (partner != null)
        {
            Expect(await RelayTo(prep, partner), Bytes.Of(1));
            Expect(await RelayTo(write, partner), Bytes.Of(0));
        }
        Expect(await Response(prep), Bytes.Of(1));
        Expect(await Response(write), Bytes.Of(0));
    }

    private async Task ApplySlot(int slot, byte[]? partner)
    {
        var prep = RaceFrame.Encode(RaceType.Command, RaceID.NvkeyPrepare, Bytes.Of(6, 0));
        var apply = RaceFrame.Encode(RaceType.Command, RaceID.PeqGroupApply, Bytes.Concat(Bytes.Of(0), Bytes.Le16(PEQSlots.Keys(slot).Coef)));
        Expect(await Response(prep), Bytes.Of(1));
        if (partner != null) Expect(await RelayTo(apply, partner), Bytes.Of(0));
        Expect(await Response(apply), Bytes.Of(0));
    }

    private async Task<byte[]> ReadNVKeyVia(int key, byte[] partner)
    {
        await _nvkeyLock.WaitAsync();
        try
        {
            var d = await RelayTo(FlyccCommand.RequestNVKey(key), partner);
            if (d.Length < 2) throw new BudsRejectedException();
            var n = d.U16(0);
            return d.Length >= 2 + n && n > 1 ? d[2..(2 + n)] : [];
        }
        finally { _nvkeyLock.Release(); }
    }

    private static void Expect(byte[] got, byte[] wanted)
    {
        if (!got.SameAs(wanted)) throw new BudsRejectedException();
    }

    /// <summary>Payload of the agent's response to one command.</summary>
    private async Task<byte[]> Response(byte[] frame)
    {
        var id = frame.U16(4);
        var msg = await Request(frame, m => m is FlyccMessage.Other o && o.Packet.Id == id && o.Packet.Type == RaceType.Response, TimeSpan.FromSeconds(4));
        return ((FlyccMessage.Other)msg).Packet.Payload;
    }

    /// <summary>Payload of the partner's answer to a relayed command (indication <c>0x0D01</c>: address + inner response frame).</summary>
    private async Task<byte[]> RelayTo(byte[] inner, byte[] partner)
    {
        var id = inner.U16(4);
        static RacePacket? InnerOf(FlyccMessage m)
        {
            if (m is not FlyccMessage.Other { Packet: var p }) return null;
            if (p.Id != RaceID.Relay || p.Type != RaceType.Indication || p.Payload.Length < 8) return null;
            return RaceFrame.DecodeOrNull(p.Payload[2..]);
        }
        var msg = await Request(RaceFrame.Encode(RaceType.Command, RaceID.Relay, Bytes.Concat(partner, inner)), m => InnerOf(m)?.Id == id, TimeSpan.FromSeconds(4));
        return InnerOf(msg)?.Payload ?? throw new BudsRejectedException();
    }

    // ---- Internals

    /// <summary>One NVKEY read (<c>0x0A00</c>), queued behind any other NVKEY read (answers do not name their key).</summary>
    public async Task<byte[]> ReadNVKey(int key, TimeSpan? timeout = null)
    {
        await _nvkeyLock.WaitAsync();
        try
        {
            var msg = await Request(FlyccCommand.RequestNVKey(key), m => m is FlyccMessage.NvkeyValue, timeout);
            return ((FlyccMessage.NvkeyValue)msg).Value;
        }
        finally { _nvkeyLock.Release(); }
    }

    private async Task SetAndVerify(byte[] frame, int setting, string label, Func<DeviceSettings, bool> check)
    {
        var ack = (FlyccMessage.SetAck)await Request(frame, m => m is FlyccMessage.SetAck a && a.Setting == setting);
        if (!ack.Ok) throw new BudsRejectedException();
        var after = await ReadSettings();
        if (!check(after)) throw new BudsVerificationException($"{label} not applied");
    }

    /// <summary>Sends frame and waits for the first message that matches.</summary>
    public async Task<FlyccMessage> Request(byte[] frame, Func<FlyccMessage, bool> match, TimeSpan? timeout = null)
    {
        var waiter = new Waiter(match, new TaskCompletionSource<FlyccMessage>(TaskCreationOptions.RunContinuationsAsynchronously));
        lock (_gate) _waiters.Add(waiter);
        try
        {
            Send(frame);
            var result = waiter.Result.Task;
            if (await Task.WhenAny(result, Task.Delay(timeout ?? RequestTimeout)) != result) throw new BudsTimeoutException();
            return await result;
        }
        finally
        {
            lock (_gate) _waiters.Remove(waiter);
        }
    }

    private void Send(byte[] frame)
    {
        var verdict = OutgoingGuard.Check(frame);
        if (!verdict.Allowed) throw new BudsBlockedException(verdict.Reason);
        try
        {
            _transport.Write(frame);
        }
        catch (TransportException e)
        {
            throw e.Message.StartsWith("blocked", StringComparison.Ordinal) ? new BudsBlockedException(e.Message) : new BudsNotConnectedException();
        }
        catch (Exception)
        {
            throw new BudsNotConnectedException();
        }
        Append(LogDirection.TX, RaceFrame.DecodeOrNull(frame) is { } p ? Describe(p) : "?", frame);
    }

    private void Receive(byte[] chunk)
    {
        List<StreamItem> items;
        lock (_gate) items = _stream.Feed(chunk);
        foreach (var item in items)
        {
            switch (item)
            {
                case StreamItem.Packet { Value: var p }:
                {
                    bool wasSilent;
                    lock (_gate)
                    {
                        _heardOnThisLink = true;
                        wasSilent = _state.IsSilent;
                    }
                    if (wasSilent)
                    {
                        Update(s => s with { IsSilent = false });
                        Append(LogDirection.INFO, "The earbuds answer again");
                        _ = Task.Run(async () =>
                        {
                            try { await Refresh(); } catch (Exception) { }
                            if (State.IsReady) OnConnected?.Invoke();
                        });
                    }
                    var msg = FlyccMessage.Of(p);
                    Append(LogDirection.RX, Describe(p), p.Bytes);
                    Apply(msg);
                    Waiter? w;
                    lock (_gate)
                    {
                        w = _waiters.FirstOrDefault(x => x.Match(msg));
                        if (w != null) _waiters.Remove(w);
                    }
                    w?.Result.TrySetResult(msg);
                    break;
                }
                case StreamItem.Junk { Bytes: var b }:
                    Append(LogDirection.RX, "No complete RACE frame", b);
                    break;
                case StreamItem.Incomplete { Bytes: var b }:
                    Append(LogDirection.RX, "No complete RACE frame", b);
                    break;
            }
        }
    }

    private void Apply(FlyccMessage msg)
    {
        switch (msg)
        {
            case FlyccMessage.BatteryMsg { Battery: var b }:
                Update(s => s with { Battery = b });
                break;
            case FlyccMessage.Settings { Value: var v }:
                Update(s => s with { Settings = v });
                break;
            case FlyccMessage.Info { Data: var d }:
                Update(s => s.DeviceInfo != null && s.DeviceInfo.AsSpan().SequenceEqual(d) ? s : s with { DeviceInfo = d });
                break;
            // Pushed when changed on the bud itself; re-read to keep the whole state consistent.
            case FlyccMessage.NoiseControlChanged:
                _ = Task.Run(async () => { try { await ReadSettings(); } catch (Exception) { } });
                break;
            // Lid opened or closed (or buds in/out of the case): the push carries no levels, so read them.
            case FlyccMessage.StatusEvent { Event: CaseEvent }:
                _ = Task.Run(async () => { try { await ReadBattery(); } catch (Exception) { } });
                break;
        }
    }

    private async Task LinkReady()
    {
        CancellationTokenSource keepAlive;
        lock (_gate)
        {
            _state = _state with { IsReady = true, IsSilent = false };
            _heardOnThisLink = false;
            _stream.Reset();
            _keepAlive?.Cancel();
            keepAlive = _keepAlive = new CancellationTokenSource();
        }
        StateChanged?.Invoke();
        Append(LogDirection.INFO, "Connected");
        if (KeepAlive > TimeSpan.Zero) _ = KeepAliveLoop(KeepAlive, keepAlive.Token);

        // Right after connecting the buds sometimes miss the first request; try the initial read a few times.
        for (var attempt = 0; attempt < 3; attempt++)
        {
            try
            {
                await Refresh();
                break;
            }
            catch (Exception)
            {
                bool heard;
                lock (_gate) heard = _heardOnThisLink;
                // Two tries and not a single packet: say so now (the keep-alive keeps asking, Receive takes it from
                // there) instead of after the third.
                if (attempt >= 2 || !State.IsReady || (attempt > 0 && !heard)) break;
                await Task.Delay(600);
            }
        }
        if (!State.IsReady || keepAlive.IsCancellationRequested) return;
        bool heardAny;
        lock (_gate) heardAny = _heardOnThisLink;
        if (!heardAny)
        {
            Update(s => s with { IsSilent = true });
            Append(LogDirection.INFO, "The earbuds do not answer");
            return;
        }
        OnConnected?.Invoke();
    }

    private async Task KeepAliveLoop(TimeSpan interval, CancellationToken token)
    {
        try
        {
            while (!token.IsCancellationRequested)
            {
                // Ask more often while the buds stay silent, so they come back quickly once they are free.
                var wait = State.IsSilent && interval > TimeSpan.FromSeconds(5) ? TimeSpan.FromSeconds(5) : interval;
                await Task.Delay(wait, token);
                if (!State.IsReady) return;
                try { await ReadSettings(); } catch (BudsException) { }
            }
        }
        catch (OperationCanceledException) { }
    }

    private void LinkLost()
    {
        List<Waiter> pending;
        lock (_gate)
        {
            // Custom curve unknown after a reconnect (RAM only), other buds may connect next.
            _state = _state with
            {
                IsReady = false, IsSilent = false, CustomEQ = null, CustomSlots = null, Chip = null, ChipUnknown = false, DeviceInfo = null,
                BuildInfo = null, AudioLink = null,
            };
            _buildInfoRead = false;
            _keepAlive?.Cancel();
            pending = _waiters.ToList();
            _waiters.Clear();
        }
        StateChanged?.Invoke();
        Append(LogDirection.INFO, "Disconnected");
        foreach (var w in pending) w.Result.TrySetException(new BudsNotConnectedException());
    }

    private void Update(Func<BudsState, BudsState> change)
    {
        lock (_gate) _state = change(_state);
        StateChanged?.Invoke();
    }

    private void Append(LogDirection dir, string text, byte[]? bytes = null)
    {
        var e = new LogEntry(DateTimeOffset.Now, dir, text, bytes ?? []);
        lock (_gate)
        {
            _log.Add(e);
            if (_log.Count > LogLimit) _log.RemoveRange(0, _log.Count - LogLimit);
        }
        LogAppended?.Invoke(e);
    }

    private sealed class Once { public Task? Current; }

    /// <summary>Runs body once for all concurrent callers of the same slot (outside the lock).</summary>
    private Task Shared(Once slot, Func<Task> body)
    {
        TaskCompletionSource tcs;
        lock (_gate)
        {
            if (slot.Current is { IsCompleted: false } running) return running;
            tcs = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            slot.Current = tcs.Task;
        }
        _ = Run();
        return tcs.Task;

        async Task Run()
        {
            try { await body(); tcs.SetResult(); }
            catch (Exception e) { tcs.SetException(e); }
        }
    }

    public static string Describe(RacePacket p)
    {
        var prefix = $"{p.Type.ShortName()} 0x{p.Id:X4}";
        var d = p.Payload;
        if (p.Type == RaceType.Command && p.Id == RaceID.Vendor && d.Length >= 5 && d[0] == VendorSub.Set)
        {
            int v = d[4];
            return d[1] switch
            {
                SettingID.NoiseControl => $"{prefix} Noise Control → {(Flycc.NoiseControlOf(v) is { } n ? n.LogName() : v.ToString())}",
                SettingID.EqPreset => $"{prefix} EQ-Preset → {(Flycc.EQPresetOf(v) is { } e ? e.DisplayName() : v.ToString())}",
                _ => Flycc.BudsOptionOf(d[1]) is { } o ? $"{prefix} {o.LogName()} → {v}" : $"{prefix} Setting 0x{d[1]:X2} → {v}",
            };
        }
        if (p.Type == RaceType.Command)
        {
            if (p.Id == RaceID.Vendor && d.Length > 0)
            {
                if (d[0] == VendorSub.Info) return $"{prefix} Request device info";
                if (d[0] == VendorSub.Settings) return $"{prefix} Read settings";
            }
            if (p.Id == RaceID.PeqRealtime && AirohaPEQ.ParseRealtimePayload(d) is { } blocks)
                return $"{prefix} Custom EQ: {(blocks.Count > 0 && blocks[0].Shorts.Length > 0 ? blocks[0].Shorts[0] : 0)} band(s), {blocks.Count} rates";
            if (p.Id == RaceID.NvkeyRead && d.Length == 4) return $"{prefix} Read NVKEY 0x{d.U16(0):X4}";
            switch (p.Id)
            {
                case RaceID.NvkeyPrepare when d.Length == 2: return $"{prefix} Prepare NVKEY write ({d.U16(0)} bytes)";
                case RaceID.NvkeyWrite when d.Length >= 2: return $"{prefix} Write NVKEY 0x{d.U16(0):X4} (EQ slot)";
                case RaceID.PeqGroupApply when d.Length == 3: return $"{prefix} Apply EQ slot (0x{d.U16(1):X4})";
                case RaceID.EqSelect when d.Length == 3: return $"{prefix} Select EQ group {d[2]}";
                case RaceID.EqCurrent: return $"{prefix} Read selected EQ group";
                case RaceID.Targets: return $"{prefix} Request buds";
                case RaceID.Relay when d.Length >= 8 && RaceFrame.DecodeOrNull(d[2..]) is { } inner:
                    return $"{prefix} to second bud: {Describe(inner)}";
            }
            return prefix;
        }
        static string F(Level l) => $"{l.Percent} %{(l.Charging ? " ⚡" : "")}";
        return FlyccMessage.Of(p) switch
        {
            FlyccMessage.BatteryMsg { Battery: var b } =>
                $"{prefix} Battery L {F(b.Left)}, R {F(b.Right)}, Case {F(b.Case)}, lid {(b.LidOpen ? "open" : "closed")}",
            FlyccMessage.Settings { Value: var s } =>
                $"{prefix} Settings: {(s.NoiseControl is { } n ? n.LogName() : "?")}, EQ {(s.EqPreset is { } e ? e.DisplayName() : s.EqSelection is { } g && g > Flycc.Presets.Length ? $"group {g} (custom slot)" : "?")}",
            FlyccMessage.SetAck a => $"{prefix} Set 0x{a.Setting:X2}: {(a.Ok ? "OK" : "rejected")}",
            FlyccMessage.NoiseControlChanged c => $"{prefix} Noise Control on the bud → {c.Value.LogName()}",
            FlyccMessage.GameModeChanged g => $"{prefix} Gaming mode {(g.On ? "on" : "off")}",
            FlyccMessage.StatusEvent ev => $"{prefix} Status-Event 0x{ev.Event:X2}",
            FlyccMessage.Info => $"{prefix} Device info",
            FlyccMessage.NvkeyValue nv => $"{prefix} NVKEY value ({nv.Value.Length} bytes)",
            FlyccMessage.PeqAck ack => $"{prefix} Custom EQ: {(ack.Ok ? "OK" : "rejected")}",
            _ => prefix,
        };
    }
}
