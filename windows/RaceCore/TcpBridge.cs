// Transport to the Mac's real Bluetooth connection, for testing in a VM without Bluetooth: `racekit-demo bridge`
// (RaceKit, macOS) holds the CoreBluetooth link to the buds and relays raw RACE bytes over TCP. The bridge accepts a
// client only while the buds are connected and closes it when they drop, so "connected" here means "buds ready".
// The bridge checks every frame with its own OutgoingGuard; this side checks too, before anything leaves.

using System.Net.Sockets;

namespace FlyEQ.Race;

public sealed class TcpBridge(string host, int port = TcpBridge.DefaultPort) : IRaceTransport, IDisposable
{
    public const int DefaultPort = 47100;

    private IRaceTransportListener? _listener;
    private TcpClient? _client;
    private NetworkStream? _stream;
    private CancellationTokenSource? _run;
    private readonly object _writeGate = new();

    public string Host { get; } = host;
    public int Port { get; } = port;

    /// <summary>Seconds between connection attempts while the bridge is not reachable.</summary>
    public TimeSpan RetryDelay { get; set; } = TimeSpan.FromSeconds(3);

    public bool IsReady { get; private set; }

    /// <summary>Last connection problem, for the UI ("bridge not reachable").</summary>
    public string? LastError { get; private set; }

    public event Action? StatusChanged;

    public void Attach(IRaceTransportListener listener) => _listener = listener;

    /// <summary>Connects and keeps reconnecting until <see cref="Stop"/>.</summary>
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
    }

    public void Write(byte[] frame)
    {
        var verdict = OutgoingGuard.Check(frame);
        if (!verdict.Allowed) throw new TransportException($"blocked: {verdict.Reason}");
        var s = _stream;
        if (!IsReady || s == null) throw new TransportException("not connected");
        try
        {
            lock (_writeGate) s.Write(frame);
        }
        catch (Exception e) when (e is IOException or ObjectDisposedException or SocketException)
        {
            throw new TransportException("not connected");
        }
    }

    private async Task Loop(CancellationToken token)
    {
        var buffer = new byte[4096];
        while (!token.IsCancellationRequested)
        {
            try
            {
                var client = new TcpClient { NoDelay = true };
                await client.ConnectAsync(Host, Port, token);
                _client = client;
                _stream = client.GetStream();
                IsReady = true;
                LastError = null;
                StatusChanged?.Invoke();
                _listener?.OnReady();
                while (!token.IsCancellationRequested)
                {
                    var n = await _stream.ReadAsync(buffer, token);
                    if (n <= 0) break;
                    _listener?.OnData(buffer[..n]);
                }
                LastError = "The bridge closed the connection";
            }
            catch (OperationCanceledException)
            {
                break;
            }
            catch (Exception e) when (e is SocketException or IOException)
            {
                LastError = e.Message;
            }
            var wasReady = IsReady;
            Close();
            StatusChanged?.Invoke();
            if (wasReady) _listener?.OnDisconnect();
            try { await Task.Delay(RetryDelay, token); } catch (OperationCanceledException) { break; }
        }
    }

    private void Close()
    {
        IsReady = false;
        try { _stream?.Dispose(); } catch (Exception) { }
        try { _client?.Dispose(); } catch (Exception) { }
        _stream = null;
        _client = null;
    }

    public void Dispose() => Stop();
}
