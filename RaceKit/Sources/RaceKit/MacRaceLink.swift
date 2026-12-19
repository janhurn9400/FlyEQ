#if os(macOS)
import Foundation

/// The Mac's RACE link: GATT first (`CoreBluetoothLink`, verified on AB1571AM), classic RFCOMM (`RFCOMMLink`) only
/// when GATT has found nothing for `fallbackDelay` and a connected device lists the Airoha SPP service in its SDP
/// record. That covers buds whose firmware offers RACE over SPP but not over GATT, as Flycc Android uses it.
/// Opening the channel sends nothing; frames go through `OutgoingGuard` on both paths.
@MainActor
public final class MacRaceLink: RaceLink {
    public let gatt: CoreBluetoothLink
    private var rfcomm: RFCOMMLink?

    /// How long GATT may search before RFCOMM is tried.
    public var fallbackDelay: Duration = .seconds(6)
    /// Testing (`racekit-demo --rfcomm`): skip GATT and use RFCOMM only.
    public var rfcommOnly = false

    public private(set) var state: CoreBluetoothLink.State = .idle {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    public var onStateChange: ((CoreBluetoothLink.State) -> Void)?
    public var onReady: (() -> Void)?
    public var onData: (([UInt8]) -> Void)?
    public var onDisconnect: (() -> Void)?

    public var isReady: Bool { rfcomm?.isReady ?? gatt.isReady }
    /// The buds are talked to over RFCOMM right now (for the diagnostics report and the settings).
    public var usesRFCOMM: Bool { rfcomm?.isReady == true }
    public var deviceID: String? { rfcomm?.isReady == true ? rfcomm?.deviceID : gatt.deviceID }

    private var wanted = false
    private var fallbackTask: Task<Void, Never>?
    private var trying = false

    public init(restoreIdentifier: String? = nil) {
        gatt = CoreBluetoothLink(restoreIdentifier: restoreIdentifier)
        gatt.onStateChange = { [weak self] s in
            guard let self, self.rfcomm == nil else { return }
            // While RFCOMM is being opened the state shows that attempt, unless GATT got there first.
            if case .ready = s { self.state = s } else if !self.trying { self.state = s }
            self.armFallback(s)
        }
        gatt.onReady = { [weak self] in
            guard let self, self.rfcomm == nil else { return }
            self.onReady?()
        }
        gatt.onData = { [weak self] bytes in
            guard let self, self.rfcomm == nil else { return }
            self.onData?(bytes)
        }
        gatt.onDisconnect = { [weak self] in
            guard let self, self.rfcomm == nil else { return }
            self.onDisconnect?()
        }
    }

    public func start() {
        wanted = true
        guard rfcomm == nil else { return }
        if rfcommOnly {
            state = .searching
            Task { await tryRFCOMM() }
        } else {
            gatt.start()
        }
    }

    public func reconnect() {
        guard !isReady else { return }
        wanted = true
        if rfcommOnly { Task { await tryRFCOMM() } } else { gatt.reconnect() }
    }

    public func stop() {
        wanted = false
        fallbackTask?.cancel()
        fallbackTask = nil
        rfcomm?.close()
        rfcomm = nil
        gatt.stop()
        state = .idle
    }

    public func write(_ frame: [UInt8]) throws(TransportError) {
        if let rfcomm { try rfcomm.write(frame) } else { try gatt.write(frame) }
    }

    public var linkInfo: String? { rfcomm?.linkInfo ?? gatt.linkInfo }

    // MARK: - Fallback

    private func armFallback(_ s: CoreBluetoothLink.State) {
        switch s {
        case .searching, .disconnected:
            guard fallbackTask == nil else { return }
            fallbackTask = Task { [weak self, fallbackDelay] in
                try? await Task.sleep(for: fallbackDelay)
                guard !Task.isCancelled else { return }
                await self?.tryRFCOMM()
            }
        default:
            fallbackTask?.cancel()
            fallbackTask = nil
        }
    }

    private func tryRFCOMM() async {
        fallbackTask = nil
        guard wanted, rfcomm == nil, !gatt.isReady, !trying,
              let candidate = RFCOMMLink.candidates().first else { return rearm() }
        trying = true
        state = .connecting(candidate.name)
        defer { trying = false }
        do {
            let link = try await RFCOMMLink.open(candidate)
            // GATT may have come up meanwhile, or the user stopped: keep the path that is there.
            guard wanted, !gatt.isReady else {
                link.close()
                state = gatt.state
                return
            }
            adopt(link)
        } catch {
            state = rfcommOnly ? .searching : gatt.state
            rearm()
        }
    }

    /// Still searching over GATT: look again after the delay (the buds may connect for audio later).
    private func rearm() {
        guard wanted, rfcomm == nil else { return }
        if rfcommOnly {
            guard fallbackTask == nil else { return }
            fallbackTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                await self?.tryRFCOMM()
            }
        } else {
            armFallback(gatt.state)
        }
    }

    private func adopt(_ link: RFCOMMLink) {
        rfcomm = link
        gatt.stop()
        link.onData = { [weak self] in self?.onData?($0) }
        link.onDisconnect = { [weak self] in self?.rfcommLost() }
        state = .ready(link.name)
        onReady?()
    }

    private func rfcommLost() {
        rfcomm = nil
        state = .disconnected
        onDisconnect?()
        guard wanted else { return }
        if rfcommOnly { rearm() } else { gatt.start() }
    }
}
#endif
