import Foundation

/// The link the app uses: Airoha earbuds over RACE (`race`), and while none are found, BES2600 earbuds (`bes`). One
/// pair at a time; the other side rests meanwhile.
@MainActor
public final class BudsLink: RaceLink {
    public let race: any RaceLink
    public let besLink: BESLink

    public private(set) var state: CoreBluetoothLink.State = .idle {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    public var onStateChange: ((CoreBluetoothLink.State) -> Void)?
    public var onReady: (() -> Void)?
    public var onData: (([UInt8]) -> Void)?
    public var onDisconnect: (() -> Void)?

    public var isReady: Bool { usesBES || race.isReady }
    public var bes: BESControl? { besLink.control }
    public var deviceID: String? { usesBES ? besLink.deviceID : race.deviceID }
    public var linkInfo: String? { usesBES ? "BES2600 over GATT" : race.linkInfo }

    private var usesBES = false

    public init(race: any RaceLink, bes: BESLink) {
        self.race = race
        besLink = bes
        race.onStateChange = { [weak self] in self?.raceChanged($0) }
        race.onReady = { [weak self] in self?.onReady?() }
        race.onData = { [weak self] in self?.onData?($0) }
        race.onDisconnect = { [weak self] in self?.onDisconnect?() }
        bes.onReady = { [weak self] in self?.besReady() }
        bes.onLost = { [weak self] in self?.besLost() }
    }

    public func start() { if !usesBES { race.start() } }

    public func reconnect() {
        guard !isReady else { return }
        race.reconnect()
        besLink.reconnect()
    }

    public func stop() {
        race.stop()
        besLink.stop()
    }

    public func write(_ frame: [UInt8]) throws(TransportError) {
        guard !usesBES else { throw .blocked("BES2600 earbuds speak no RACE") }
        try race.write(frame)
    }

    private func raceChanged(_ s: CoreBluetoothLink.State) {
        guard !usesBES else { return }
        switch s {
        case .searching, .disconnected: besLink.start()
        case .connecting: break
        case .ready, .idle, .bluetoothOff, .unauthorized, .unsupported: besLink.stop()
        }
        state = s
    }

    private func besReady() {
        guard !race.isReady else { return besLink.stop() }
        usesBES = true
        race.stop()
        state = .ready(besLink.name ?? BESControl.chipName)
        onReady?()
    }

    private func besLost() {
        guard usesBES else { return }
        usesBES = false
        state = .disconnected
        onDisconnect?()
        race.start()
    }
}
