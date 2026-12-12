// Stand-in for the earbuds without Bluetooth: the app's demo mode (-demo) and the mock in the session tests.
// Answers like the real AB1571AM buds did (live 2026-12-03); refuses anything the guard does not allow.
// Mirror of android/race DemoBuds.kt, FlyEQ/Sources/DemoBuds.swift and the MockBuds in RaceKit's tests.

using System.Text;
using System.Threading.Channels;

namespace FlyEQ.Race;

public sealed class MockBuds : IRaceTransport
{
    private readonly TimeSpan _replyDelay;
    private IRaceTransportListener? _listener;
    private readonly object _gate = new();
    private readonly Channel<(DateTime Due, byte[] Frame)> _replies = Channel.CreateUnbounded<(DateTime, byte[])>();

    public MockBuds(TimeSpan? replyDelay = null, string chipName = "AB1571AM_Earbuds", IReadOnlyDictionary<int, byte[]>? nvkeys = null)
    {
        _replyDelay = replyDelay ?? TimeSpan.FromMilliseconds(250);
        ChipName = chipName;
        NVKeys = nvkeys ?? new Dictionary<int, byte[]>();
        var defaultGroupList = Bytes.Concat([Bytes.Le16(5), .. Enumerable.Range(0, 5).Select(i => Bytes.Concat(Bytes.Le16(1), Bytes.Le16(0), Bytes.Le16(0xE410 + i)))]);
        _stored = [new() { [PEQSlots.GroupList] = defaultGroupList }, new() { [PEQSlots.GroupList] = defaultGroupList }];
        _ = Task.Run(DeliveryLoop);
    }

    /// <summary>Mock buds for the app's demo mode: factory curves included.</summary>
    public static MockBuds Demo() => new(nvkeys: DemoStock.NVKeys);

    public string ChipName { get; set; }

    /// <summary>Further NVKEY values (key → data), e.g. the factory curves. Unknown keys answer one 00 byte.</summary>
    public IReadOnlyDictionary<int, byte[]> NVKeys { get; set; }

    public bool IsReady { get; private set; } = true;

    public byte[] Settings { get; set; } = Bytes.FromHex("0a0100000201020201025400010101010164642001000100000000ffffff01ffff0100ffff00ff")!;

    /// <summary>right 100 %, left 95 % charging, case 62 %, lid open</summary>
    public byte[] Info { get; set; } = Bytes.Of(0x09, 0x91, 0xAD, 0x63, 0x63, 0x21, 0x78, 0x1B, 0x00, 0x64, 0xDF, 0x3E, 0x85);

    /// <summary>Simulates firmware that acks but does not apply.</summary>
    public bool IgnoreSets { get; set; }

    /// <summary>Simulates no answer at all.</summary>
    public bool Silent { get; set; }

    /// <summary>Answers <c>0x0E03</c> with a non-zero status.</summary>
    public bool RejectPEQ { get; set; }

    /// <summary>Split every answer in two chunks to exercise reassembly.</summary>
    public bool SplitReplies { get; set; }

    /// <summary>No partner bud (only one bud connected): slot writes go to the agent only.</summary>
    public bool Single { get; set; }

    private readonly List<byte[]> _written = [];

    public IReadOnlyList<byte[]> Written { get { lock (_gate) return _written.ToList(); } }

    public void ClearWritten() { lock (_gate) _written.Clear(); }

    /// <summary>NVKEYs written by the custom EQ slot frames, per bud (agent, partner); they start with the five presets.</summary>
    private readonly List<Dictionary<int, byte[]>> _stored;
    private static readonly byte[] Partner = Bytes.Of(0x05, 0x04);

    /// <summary>Puts a curve into slot 1 of both buds as Flycc would have saved it (for the demo list).</summary>
    public void SeedForeignSlot(IReadOnlyList<PEQBand>? bands = null)
    {
        bands ??= [new PEQBand(60.0, 4.0, 0.8), new PEQBand(3000.0, -2.0, 1.2), new PEQBand(10000.0, 3.0, 0.9)];
        var keys = PEQSlots.Keys(0);
        lock (_gate)
        {
            var list = PEQSlots.GroupListAdding(_stored[0][PEQSlots.GroupList], 0);
            if (list == null) return;
            foreach (var bud in _stored)
            {
                bud[keys.Ui] = PEQSlots.UiData(bands);
                bud[keys.Extra] = PEQSlots.ExtraData(0, bands.Count);
                bud[keys.Coef] = PEQSlots.CoefficientData(bands);
                bud[PEQSlots.GroupList] = list;
            }
        }
    }

    private int GroupCount => PEQSlots.ParseGroupList(_stored[0][PEQSlots.GroupList])!.Count;
    private int Selection => (Settings[DeviceSettings.EqPresetIndex] & 0x0F) + 1;

    private void Select(int index) => Settings[DeviceSettings.EqPresetIndex] = (byte)((GroupCount << 4) | (index - 1));

    /// <summary>The answer of one bud to a slot frame (id, payload), null for anything else.</summary>
    private (int Id, byte[] Payload)? SlotAnswer(RacePacket p, int bud)
    {
        var d = p.Payload;
        switch (p.Id)
        {
            case RaceID.NvkeyPrepare: return (p.Id, Bytes.Of(1));
            case RaceID.NvkeyWrite:
                _stored[bud][d.U16(0)] = d[2..];
                return (p.Id, Bytes.Of(0));
            case RaceID.PeqGroupApply: return (p.Id, Bytes.Of(0));
            case RaceID.NvkeyRead:
                var value = _stored[bud].GetValueOrDefault(d.U16(0)) ?? NVKeys.GetValueOrDefault(d.U16(0)) ?? Bytes.Of(0);
                return (p.Id, Bytes.Concat(Bytes.Le16(value.Length), value));
            default: return null;
        }
    }

    public void Attach(IRaceTransportListener listener) => _listener = listener;

    public void Write(byte[] frame)
    {
        var verdict = OutgoingGuard.Check(frame);
        if (!verdict.Allowed) throw new TransportException($"blocked: {verdict.Reason}");
        if (!IsReady) throw new TransportException("not connected");
        lock (_gate)
        {
            _written.Add(frame);
            var p = RaceFrame.DecodeOrNull(frame);
            if (p == null || Silent) return;
            Answer(p);
        }
    }

    private void Answer(RacePacket p)
    {
        switch (p.Id)
        {
            case RaceID.Targets: Reply(Single ? Bytes.Of(0) : Partner, p.Id); return;
            case RaceID.EqCurrent: Reply(Bytes.Of(0, 0, 0, Selection), p.Id); return;
            // Real answers of AB1571AM (shared/fixtures/sdk-queries.json).
            case RaceID.BuildInfo:
                Reply(Bytes.FromHex("006162313537785f65766b000000000000496f545f53444b5f666f725f42545f417564696f5f56332e31302e302e63343373705f5946595f310000000000000000323032362f30362f31352031353a30353a333920474d54202b30383a3030000000000000000000000000000000000000")!, p.Id);
                return;
            case RaceID.AudioLink: Reply(Bytes.FromHex("0000e022020002ffff00e80300")!, p.Id); return;
            case RaceID.EqSelect:
                Select(p.Payload[2]);
                Reply(Bytes.Of(0), p.Id);
                return;
            case RaceID.Relay:
            {
                var inner = RaceFrame.DecodeOrNull(p.Payload[2..]);
                if (inner == null || SlotAnswer(inner, 1) is not { } a) return;
                Reply(Bytes.Of(0), p.Id);
                Reply(Bytes.Concat(Partner, RaceFrame.Encode(RaceType.Response, a.Id, a.Payload)), p.Id, RaceType.Indication);
                return;
            }
            case RaceID.NvkeyPrepare or RaceID.NvkeyWrite or RaceID.PeqGroupApply:
            {
                if (SlotAnswer(p, 0) is { } a) Reply(a.Payload, a.Id);
                return;
            }
        }
        if (p.Id == RaceID.NvkeyRead && p.Payload.Length == 4)
        {
            var key = p.Payload.U16(0);
            var value = key switch
            {
                ChipInfo.NameKey => Encoding.ASCII.GetBytes(ChipName),
                ChipInfo.FirmwareKey => Encoding.ASCII.GetBytes("V310.1.705.59"),
                _ => _stored[0].GetValueOrDefault(key) ?? NVKeys.GetValueOrDefault(key) ?? Bytes.Of(0),
            };
            Reply(Bytes.Concat(Bytes.Le16(value.Length), value), RaceID.NvkeyRead);
            return;
        }
        if (p.Id == RaceID.PeqRealtime)
        {
            Reply(Bytes.Of(RejectPEQ ? 1 : 0), RaceID.PeqRealtime);
            return;
        }
        if (p.Id != RaceID.Vendor || p.Payload.Length == 0) return;
        switch (p.Payload[0])
        {
            case VendorSub.Info:
                Reply(Info);
                break;
            case VendorSub.Settings:
                Reply((byte[])Settings.Clone());
                Reply(Bytes.Of(0x0D, 0x04, 0x00));
                break;
            case VendorSub.Set:
            {
                int id = p.Payload[1], value = p.Payload[4];
                if (!IgnoreSets)
                {
                    if (id == SettingID.NoiseControl) Settings[DeviceSettings.NoiseControlIndex] = (byte)value;
                    else if (id == SettingID.EqPreset) Select(value + 1);
                    else if (Flycc.BudsOptionOf(id) != null && id < Settings.Length) Settings[id] = (byte)value;
                }
                Reply(id == SettingID.EqPreset ? Bytes.Of(0x0F, id, 1, 0, 0, 0x51) : Bytes.Of(0x0F, id, 1, 0, 0));
                break;
            }
        }
    }

    /// <summary>A push from the buds, e.g. noise control changed on the bud: <c>0D 08 &lt;mode&gt;</c>.</summary>
    public void Push(byte[] payload)
    {
        lock (_gate) Reply(payload);
    }

    /// <summary>Changes a settings byte as if the user did it on the bud (demo: stem press), then pushes it.</summary>
    public void SetOnBud(int index, int value)
    {
        lock (_gate) Settings[index] = (byte)value;
    }

    public void Disconnect()
    {
        IsReady = false;
        _listener?.OnDisconnect();
    }

    public void Reconnect()
    {
        IsReady = true;
        _listener?.OnReady();
    }

    private void Reply(byte[] payload, int id = RaceID.Vendor, RaceType type = RaceType.Response) =>
        _replies.Writer.TryWrite((DateTime.UtcNow + _replyDelay, RaceFrame.Encode(type, id, payload)));

    /// <summary>Delivers the replies in order, each after the reply delay.</summary>
    private async Task DeliveryLoop()
    {
        await foreach (var (due, frame) in _replies.Reader.ReadAllAsync())
        {
            var wait = due - DateTime.UtcNow;
            if (wait > TimeSpan.Zero) await Task.Delay(wait);
            var l = _listener;
            if (l == null || !IsReady) continue;
            if (SplitReplies)
            {
                var cut = frame.Length / 2;
                l.OnData(frame[..cut]);
                l.OnData(frame[cut..]);
            }
            else
            {
                l.OnData(frame);
            }
        }
    }
}
