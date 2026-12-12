// RACE over RFCOMM/SPP (Bluetooth Classic), the way Flycc Android and FlyEQ Android (SppLink.kt) talk to the buds.
// Windows has no GATT over the classic audio link, so this is the Windows path. The buds are paired and connected
// for audio; this opens the Airoha SPP service on them. The control channel is exclusive: while Flycc or FlyEQ on
// another device holds it, connecting fails and is retried.
//
// Not yet tested on real buds (no Bluetooth in the development VM); see windows/README.md.

using FlyEQ.Race;
using Windows.Devices.Bluetooth.Rfcomm;
using Windows.Devices.Enumeration;
using Windows.Networking.Sockets;

namespace FlyEQ.Model;

public sealed class RfcommTransport : IRaceTransport, IDisposable
{
    /// <summary>The Airoha SPP UUID the buds advertise in SDP (verified on AB1571AM by sonabud and FlyEQ Android).</summary>
    public static readonly Guid AirohaSpp = new("00000000-0000-0000-0099-AABBCCDDEEFF");

    public enum Status { Idle, Searching, Connecting, Ready, Unavailable }

    private IRaceTransportListener? _listener;
    private StreamSocket? _socket;
    private Stream? _output;
    private CancellationTokenSource? _run;
    private readonly object _writeGate = new();

    public Status State { get; private set; } = Status.Idle;
    public string? DeviceName { get; private set; }
    public string? LastError { get; private set; }
    public bool IsReady => State == Status.Ready;
    public event Action? StatusChanged;

    public void Attach(IRaceTransportListener listener) => _listener = listener;

    public void Start()
    {
        if (_run != null) return;
        _run = new CancellationTokenSource();
        _ = Task.Run(() => Loop(_run.Token));
    }

    public void Stop()
    {
        _run?.Cancel();
        _run = null;
        Close();
        Set(Status.Idle);
    }

    public void Write(byte[] frame)
    {
        var verdict = OutgoingGuard.Check(frame);
        if (!verdict.Allowed) throw new TransportException($"blocked: {verdict.Reason}");
        var o = _output;
        if (!IsReady || o == null) throw new TransportException("not connected");
        try
        {
            lock (_writeGate)
            {
                o.Write(frame);
                o.Flush();
            }
        }
        catch (Exception)
        {
            throw new TransportException("not connected");
        }
    }

    private async Task Loop(CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            try
            {
                Set(Status.Searching);
                var selector = RfcommDeviceService.GetDeviceSelector(RfcommServiceId.FromUuid(AirohaSpp));
                var devices = await DeviceInformation.FindAllAsync(selector);
                foreach (var info in devices)
                {
                    if (token.IsCancellationRequested) break;
                    if (await TryConnect(info, token)) await ReadLoop(token);
                }
                if (devices.Count == 0) LastError = "No paired earbuds with the Airoha service";
            }
            catch (Exception e)
            {
                LastError = e.Message;
            }
            var wasReady = IsReady;
            Close();
            Set(Status.Unavailable);
            if (wasReady) _listener?.OnDisconnect();
            try { await Task.Delay(TimeSpan.FromSeconds(3), token); } catch (OperationCanceledException) { break; }
        }
    }

    private async Task<bool> TryConnect(DeviceInformation info, CancellationToken token)
    {
        try
        {
            var service = await RfcommDeviceService.FromIdAsync(info.Id);
            if (service == null) return false;
            DeviceName = service.Device?.Name ?? info.Name;
            Set(Status.Connecting);
            var socket = new StreamSocket();
            await socket.ConnectAsync(service.ConnectionHostName, service.ConnectionServiceName,
                SocketProtectionLevel.BluetoothEncryptionAllowNullAuthentication);
            _socket = socket;
            _output = socket.OutputStream.AsStreamForWrite();
            LastError = null;
            Set(Status.Ready);
            _listener?.OnReady();
            return true;
        }
        catch (Exception e)
        {
            // Busy (another app holds the channel), out of range or switched off.
            LastError = e.Message;
            return false;
        }
    }

    private async Task ReadLoop(CancellationToken token)
    {
        var input = _socket!.InputStream.AsStreamForRead(0);
        var buffer = new byte[1024];
        while (!token.IsCancellationRequested)
        {
            var n = await input.ReadAsync(buffer, token);
            if (n <= 0) break;
            _listener?.OnData(buffer[..n]);
        }
    }

    private void Close()
    {
        if (State == Status.Ready) State = Status.Unavailable;
        try { _output?.Dispose(); } catch (Exception) { }
        try { _socket?.Dispose(); } catch (Exception) { }
        _output = null;
        _socket = null;
    }

    private void Set(Status s)
    {
        if (State == s) return;
        State = s;
        StatusChanged?.Invoke();
    }

    public void Dispose() => Stop();
}
