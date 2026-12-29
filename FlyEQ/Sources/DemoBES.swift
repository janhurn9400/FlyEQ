#if DEBUG
import Foundation
import RaceKit

/// Debug-only BES2600 earbuds (launch arguments `-demo -demoBES`), answering like the tester's pair on 2026-12-28.
/// `-demoBESForeign`: they hold an EQ from another app.
@MainActor
final class DemoBES: RaceTransport {
    var onReady: (() -> Void)?
    var onData: (([UInt8]) -> Void)?
    var onDisconnect: (() -> Void)?
    let isReady = true
    private(set) var bes: BESControl?

    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-demoBES") }

    private var state = bytes(fromHex: "a5001105020100000abd6464640000010001 6098".replacingOccurrences(of: " ", with: ""))!
    private var eq = bytes(fromHex: "A500B33202100000AC00000040000000400A00000001000000000000C0000070423333333F010000006666E6BF0000C8429A99193F01000000000030C100002C439A99193F010000000000E0C00000FA439A99193F010000009A99993E000048449A99193F01000000CDCC4C3F0080ED443333333F010000009A99993E00401C45CDCC4C3F01000000CDCC4C3E00C05A45CDCC4C3F01000000000080BF0080BB45CDCC4C3F010000000000803F00007A463333333FA0")!

    init(writable: Set<BES.Setting>) {
        var backup: BESEQ.Backup?
        let control = BESControl(writable: writable, stored: nil, store: { backup = $0 ?? backup; return true }) { [weak self] frame in
            try? await Task.sleep(for: .milliseconds(120))
            return .init(bytes: self?.answer(frame), accepted: true)
        }
        bes = control
        if ProcessInfo.processInfo.arguments.contains("-demoBESForeign") {
            Task {
                try? await Task.sleep(for: .seconds(4))
                self.eq[15] ^= 0x80  // total gain right 4 dB instead of 2
                self.eq[self.eq.count - 1] = BES.crc8Maxim(self.eq.dropLast())
            }
        }
    }

    func write(_ frame: [UInt8]) throws(TransportError) { throw .blocked("BES2600 demo") }

    private func answer(_ frame: [UInt8]) -> [UInt8]? {
        switch frame[3] {
        case 0x05: return state
        case 0x32: return eq
        case 0x33:
            let next = Array(eq[..<9]) + frame[8..<(frame.count - 1)]
            eq = next + [BES.crc8Maxim(next)]
            return []
        case 0x12:
            state[13] = frame[8]
            state[state.count - 1] = BES.crc8Maxim(state.dropLast())
            return []
        default: return nil
        }
    }
}
#endif
