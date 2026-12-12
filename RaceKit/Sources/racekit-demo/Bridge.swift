// racekit-demo bridge: lends the Mac's connection to the buds to FlyEQ for Windows running in a Parallels VM,
// so the Windows app can be tested against real buds without a Bluetooth adapter in the VM.
//
//   swift run racekit-demo bridge [--host <address>] [--port <port>]
//
// Raw RACE bytes travel both ways over one TCP connection (the counterpart is TcpBridge in windows/RaceCore).
// Safety: the listener binds only to the Parallels host-only address (bridge100, usually 10.211.55.2), never to
// every interface. Every frame the client sends is put back together and checked with OutgoingGuard before it
// reaches the buds, so the bridge sends nothing the apps could not send themselves.

#if os(macOS)
import Foundation
import Network
import RaceKit

@MainActor
final class Bridge {
    private let link = CoreBluetoothLink()
    private let listener: NWListener
    private var client: NWConnection?
    private var stream = RaceStream()

    init(host: String, port: UInt16) throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!)
        params.allowLocalEndpointReuse = true
        listener = try NWListener(using: params)
    }

    func start() {
        link.onStateChange = { state in log("LINK \(state)") }
        link.onReady = { [weak self] in log("Buds ready, waiting for FlyEQ for Windows"); _ = self }
        link.onDisconnect = { [weak self] in
            log("Buds gone, closing the client")
            self?.dropClient()
        }
        link.onData = { [weak self] bytes in
            guard let self, let client = self.client else { return }
            log("RX   \(hexString(bytes))")
            client.send(content: Data(bytes), completion: .contentProcessed { _ in })
        }
        listener.newConnectionHandler = { [weak self] conn in
            MainActor.assumeIsolated { self?.accept(conn) }
        }
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: log("Listening on \(Self.describe(self.listener)) (host-only)")
            case .failed(let error): log("Listener failed: \(error)"); exit(1)
            default: break
            }
        }
        listener.start(queue: .main)
        link.start()
    }

    nonisolated private static func describe(_ l: NWListener) -> String {
        if case .hostPort(let host, let port)? = l.parameters.requiredLocalEndpoint { return "\(host):\(port)" }
        return "?"
    }

    private func accept(_ conn: NWConnection) {
        guard link.isReady else {
            log("Client \(conn.endpoint) refused: buds not connected")
            conn.cancel()
            return
        }
        dropClient()
        log("Client \(conn.endpoint) connected")
        client = conn
        stream.reset()
        conn.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .failed, .cancelled:
                    if self?.client === conn { self?.client = nil; log("Client gone") }
                default: break
                }
            }
        }
        conn.start(queue: .main)
        receive(conn)
    }

    private func receive(_ conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, done, error in
            MainActor.assumeIsolated {
                guard let self, self.client === conn else { return }
                if let data, !data.isEmpty { self.forward([UInt8](data)) }
                if done || error != nil { self.dropClient(); return }
                self.receive(conn)
            }
        }
    }

    /// Writes each complete frame from the client to the buds, after the allowlist. Anything else is dropped.
    private func forward(_ chunk: [UInt8]) {
        for item in stream.feed(chunk) {
            guard case .packet(let p) = item else {
                log("DROP not a RACE frame from the client")
                continue
            }
            let frame = p.bytes
            let verdict = OutgoingGuard.check(frame)
            guard verdict.allowed else {
                log("BLOCK \(verdict.reason)  \(hexString(frame))")
                continue
            }
            do {
                try link.write(frame)
                log("TX   \(verdict.reason)  \(hexString(frame))")
            } catch {
                log("FAIL \(error)  \(hexString(frame))")
            }
        }
    }

    private func dropClient() {
        client?.cancel()
        client = nil
        stream.reset()
    }
}

/// The IPv4 address of the Parallels shared network on the Mac side (interface bridge100), if the VM is running.
func parallelsHostAddress() -> String? {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0, let first = list else { return nil }
    defer { freeifaddrs(list) }
    for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
        let a = p.pointee
        guard String(cString: a.ifa_name).hasPrefix("bridge1"), let sa = a.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET)
        else { continue }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
            return String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
    }
    return nil
}

private func log(_ text: String) {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    print("\(f.string(from: Date()))  \(text)")
}

@MainActor
func runBridge(_ args: [String]) async -> Never {
    setlinebuf(stdout)
    func value(_ flag: String) -> String? {
        args.firstIndex(of: flag).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
    }
    guard let host = value("--host") ?? parallelsHostAddress() else {
        print("No Parallels network found (bridge100). Start the VM first, or pass --host <address>.")
        exit(1)
    }
    // Never on every interface: the bridge is for the VM only.
    guard !["0.0.0.0", "::", "*", ""].contains(host) else {
        print("Refusing to listen on all interfaces. Pass the host-only address of the VM network.")
        exit(2)
    }
    let port = value("--port").flatMap(UInt16.init) ?? 47100
    do {
        let bridge = try Bridge(host: host, port: port)
        bridge.start()
        print("Bridge for FlyEQ for Windows. Close Flycc and the FlyEQ Mac app first. Ctrl-C to stop.")
        while true { _ = bridge; try? await Task.sleep(for: .seconds(3600)) }
    } catch {
        print("Could not listen on \(host):\(port): \(error)")
        exit(1)
    }
}
#endif
