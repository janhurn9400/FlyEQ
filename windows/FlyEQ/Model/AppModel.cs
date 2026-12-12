// App state shared by the main window, its pages and the tray flyout: one BudsSession over the chosen transport
// (Bluetooth RFCOMM, the Mac bridge or mock buds), the custom EQs and the live EQ sending.
// Everything here runs on the UI thread; session events are moved onto it.

using FlyEQ.Race;
using Microsoft.UI.Dispatching;

namespace FlyEQ.Model;

public sealed class AppModel
{
    private readonly DispatcherQueue _ui;
    private IRaceTransport? _transport;
    private readonly Dictionary<EQPreset, StockCurve> _stock = [];
    private CustomEQ? _pendingLive;
    private bool _sending;
    private IReadOnlyList<PEQBand>? _lastFit;

    public AppModel(DispatcherQueue ui, string[] args)
    {
        _ui = ui;
        Settings = Store.LoadSettings();
        CustomEQs = Store.LoadEQs();
        ActiveCustomId = Settings.ActiveCustomId;
        // Command line overrides the stored choice for this run: -demo, -bridge <host[:port]>.
        var i = Array.IndexOf(args, "-bridge");
        if (args.Contains("-demo")) RunMode = ConnectionMode.Demo;
        else if (i >= 0 && i + 1 < args.Length) { RunMode = ConnectionMode.Bridge; RunBridge = args[i + 1]; }
        else { RunMode = Settings.Connection; RunBridge = Settings.BridgeAddress; }
        Session = Connect();
    }

    public AppSettings Settings { get; }
    public ConnectionMode RunMode { get; private set; }
    public string RunBridge { get; private set; } = "";
    public BudsSession Session { get; private set; }
    public BudsState State => Session.State;
    public List<CustomEQ> CustomEQs { get; }

    /// <summary>The custom EQ playing live right now (null while a factory preset plays).</summary>
    public string? ActiveCustomId { get; private set; }

    /// <summary>Last error to show once (a write that failed, a refused command).</summary>
    public string? Error { get; private set; }

    /// <summary>Fires on the UI thread after any change of buds, EQs or connection.</summary>
    public event Action? Changed;

    public event Action<LogEntry>? LogAppended;

    // ---- Connection

    private BudsSession Connect()
    {
        IRaceTransport t = RunMode switch
        {
            ConnectionMode.Demo => MockBuds.Demo(),
            ConnectionMode.Bridge => Bridge(RunBridge),
            _ => new RfcommTransport(),
        };
        _transport = t;
        var s = new BudsSession(t);
        s.StateChanged += () => Post(OnStateChanged);
        s.LogAppended += e => _ui.TryEnqueue(() => LogAppended?.Invoke(e));
        s.OnConnected = () => Post(OnConnected);
        switch (t)
        {
            case TcpBridge b: b.StatusChanged += () => Post(Notify); b.Start(); break;
            case RfcommTransport r: r.StatusChanged += () => Post(Notify); r.Start(); break;
        }
        return s;
    }

    private static TcpBridge Bridge(string address)
    {
        var parts = address.Trim().Split(':');
        var port = parts.Length > 1 && int.TryParse(parts[1], out var p) ? p : TcpBridge.DefaultPort;
        return new TcpBridge(parts[0], port);
    }

    /// <summary>Switches the connection (Settings page) and remembers it.</summary>
    public void Reconnect(ConnectionMode mode, string bridge)
    {
        Settings.Connection = mode;
        Settings.BridgeAddress = bridge;
        Store.SaveSettings(Settings);
        switch (_transport)
        {
            case TcpBridge b: b.Stop(); break;
            case RfcommTransport r: r.Stop(); break;
        }
        RunMode = mode;
        RunBridge = bridge;
        ActiveCustomId = Settings.ActiveCustomId;
        _stock.Clear();
        _lastFit = null;
        Session = Connect();
        Notify();
    }

    /// <summary>One line about the link, for the header and the tray.</summary>
    public string ConnectionText
    {
        get
        {
            var s = State;
            if (s.IsReady)
            {
                if (s.IsSilent) return "Connected, no answer";
                var chip = s.Chip?.ShortName;
                var where = RunMode switch { ConnectionMode.Demo => "Demo", ConnectionMode.Bridge => "via Mac bridge", _ => null };
                return string.Join(" · ", new[] { "Connected", chip, where }.Where(x => x != null));
            }
            return _transport switch
            {
                TcpBridge b => b.LastError != null ? $"Mac bridge at {b.Host}:{b.Port} not reachable" : "Connecting to the Mac bridge …",
                RfcommTransport { State: RfcommTransport.Status.Connecting } r => $"Connecting to {r.DeviceName} …",
                RfcommTransport { LastError: { } e } => $"Looking for earbuds … ({e})",
                _ => "Looking for earbuds …",
            };
        }
    }

    public string? DeviceName => _transport switch
    {
        RfcommTransport r => r.DeviceName,
        MockBuds => "Demo earbuds",
        _ => null,
    };

    /// <summary>Notice for chips FlyEQ has not verified (read only or experimental).</summary>
    public string? AccessNotice
    {
        get
        {
            var s = State;
            if (!s.IsReady || s.Settings == null) return null;
            if (s.ChipUnknown) return "FlyEQ could not read the chip of these earbuds. It only shows information and sends no settings.";
            if (s.Chip == null) return null;
            return s.WriteAccess switch
            {
                WriteAccess.ReadOnly => $"These earbuds ({s.Chip.ShortName}) do not answer like Flycc earbuds. FlyEQ only shows information and sends no settings.",
                WriteAccess.Experimental => $"Experimental: {s.Chip.ShortName} is not tested. Every change is read back; FlyEQ reports unsupported functions as not applied.",
                _ => null,
            };
        }
    }

    public bool CanWrite => State.IsReady && !State.IsSilent && State.WriteAccess != WriteAccess.ReadOnly;

    // ---- Settings

    public async Task SetNoise(NoiseControl n) => await Run(() => Session.SetNoiseControl(n));

    public IReadOnlyList<EQPreset> Presets
    {
        get
        {
            var s = State;
            var count = s.Chip?.IsVerified == true ? 5 : s.Settings?.EqPresetCount ?? 5;
            return Flycc.Presets.Take(count).ToList();
        }
    }

    public async Task SetPreset(EQPreset p)
    {
        _pendingLive = null;
        if (await Run(() => Session.SetEQPreset(p))) SetActive(null);
    }

    // ---- Custom EQ

    public CustomEQ NewEQ()
    {
        var n = 1;
        while (CustomEQs.Any(e => e.Name == $"My EQ {n}")) n++;
        var eq = CustomEQ.New($"My EQ {n}", State.EqPreset ?? EQPreset.SlEq);
        CustomEQs.Add(eq);
        Store.SaveEQs(CustomEQs);
        Notify();
        return eq;
    }

    public CustomEQ? Find(string id) => CustomEQs.FirstOrDefault(e => e.Id == id);

    /// <summary>Stores an edited EQ; plays it live when it is the active one (or <paramref name="play"/>).</summary>
    public void Update(CustomEQ eq, bool play)
    {
        var i = CustomEQs.FindIndex(e => e.Id == eq.Id);
        if (i < 0) return;
        CustomEQs[i] = eq;
        Store.SaveEQs(CustomEQs);
        if (play || ActiveCustomId == eq.Id) Play(eq);
        Notify();
    }

    public void Delete(string id)
    {
        CustomEQs.RemoveAll(e => e.Id == id);
        Store.SaveEQs(CustomEQs);
        if (ActiveCustomId == id) SetActive(null);
        Notify();
    }

    public void Duplicate(string id)
    {
        if (Find(id) is not { } eq) return;
        CustomEQs.Insert(CustomEQs.IndexOf(eq) + 1, eq with { Id = Guid.NewGuid().ToString(), Name = $"{eq.Name} copy" });
        Store.SaveEQs(CustomEQs);
        Notify();
    }

    public bool AllowsCustomEQ => State.IsReady && !State.IsSilent && State.AllowsCustomEQ;

    /// <summary>
    /// Plays a custom EQ live (<c>0x0E03</c>, RAM only): its factory tuning plus the user's curve, fitted into the
    /// chip's ten bands and level-matched like on iOS and Android. While one curve is on its way, only the newest
    /// waiting one follows (slider drags).
    /// </summary>
    public void Play(CustomEQ eq)
    {
        SetActive(eq.Id);
        _pendingLive = eq;
        if (!_sending) _ = SendLive();
    }

    private async Task SendLive()
    {
        _sending = true;
        try
        {
            while (_pendingLive is { } eq)
            {
                _pendingLive = null;
                if (!AllowsCustomEQ) break;
                StockCurve? curve = null;
                if (eq.Base is { } b) curve = await StockCurveFor(b);
                var warm = _lastFit;
                var (bands, master) = await Task.Run(() =>
                {
                    var fitted = curve != null ? PEQFit.Tuned(curve, eq.Bands, warm) : eq.Bands.ToList();
                    return (fitted, PEQFit.LevelMatchedMaster(fitted, PEQFit.TargetDB(curve, eq.Bands)));
                });
                _lastFit = bands;
                if (!await Run(() => Session.SetCustomEQ(bands, master))) break;
            }
        }
        finally
        {
            _sending = false;
        }
    }

    private async Task<StockCurve?> StockCurveFor(EQPreset p)
    {
        if (_stock.TryGetValue(p, out var c)) return c;
        try
        {
            c = await Session.ReadStockCurve(p);
            _stock[p] = c;
            return c;
        }
        catch (BudsException)
        {
            return null;
        }
    }

    private void SetActive(string? id)
    {
        if (ActiveCustomId == id) return;
        ActiveCustomId = id;
        Notify();
        // Demo buds are not real: what plays there must never be sent to real buds later.
        if (RunMode == ConnectionMode.Demo) return;
        Settings.ActiveCustomId = id;
        Settings.ActiveOverSelection = id == null ? null : State.EqSelection;
        Store.SaveSettings(Settings);
    }

    // ---- Plumbing

    private void OnStateChanged() => Notify();

    private void OnConnected()
    {
        _stock.Clear();
        _lastFit = null;
        // The live curve lives in RAM: play the active custom EQ again after a reconnect, but only over the same
        // selection it played over. Another device may have picked something else meanwhile.
        if (ActiveCustomId != null && Find(ActiveCustomId) is { } eq && AllowsCustomEQ)
        {
            if (RunMode == ConnectionMode.Demo || (State.EqSelection is { } sel && sel == Settings.ActiveOverSelection)) Play(eq);
            else SetActive(null);
        }
        Notify();
    }

    private async Task<bool> Run(Func<Task> action)
    {
        try
        {
            Error = null;
            await action();
            return true;
        }
        catch (Exception e) when (e is BudsException or PEQException)
        {
            Error = e switch
            {
                BudsTimeoutException => "The earbuds did not answer.",
                BudsNotConnectedException => "The earbuds are not connected.",
                BudsUnverifiedChipException u => $"FlyEQ does not send this to {u.Chip} earbuds.",
                BudsVerificationException v => $"Not applied: {v.Message}.",
                _ => e.Message,
            };
            Notify();
            return false;
        }
    }

    public void ClearError() => Error = null;

    private void Post(Action a) => _ui.TryEnqueue(() => a());

    private void Notify() => Changed?.Invoke();
}
