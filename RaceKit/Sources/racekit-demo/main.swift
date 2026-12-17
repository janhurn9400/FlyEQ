// racekit-demo: try RaceKit's CoreBluetooth path from Terminal (macOS).
//
//   swift run racekit-demo status            read battery + settings
//   swift run racekit-demo listen [seconds]  stay connected, print everything
//   swift run racekit-demo noise <off|anc|transparency|adaptive>
//   swift run racekit-demo eq <sl|pure-voice|electric|hifi|ultra-bass>
//   swift run racekit-demo slots             read the four custom EQ slots (read only)
//   swift run racekit-demo slot-test <1-4>   save 1 kHz +6 dB (master -4 dB) to a free slot, hold 8 s, reset it to flat
//   swift run racekit-demo slot-select <1-4> activate a saved custom slot
//   swift run racekit-demo peq-long          live 10-band EQ (bass boost, 433-byte frame, RAM only), hold 8 s, restore
//   swift run racekit-demo bridge [--host a] [--port p]  lend the buds to FlyEQ for Windows in a Parallels VM
//
//   --rfcomm  with any command but bridge: talk over classic RFCOMM (Airoha SPP) instead of GATT
//
// Close Flycc on the iPhone first. Terminal needs the Bluetooth permission.

#if os(macOS)
import Foundation
import RaceKit

let noiseNames: [String: NoiseControl] = ["off": .off, "anc": .anc, "transparency": .transparency, "adaptive": .adaptive]
let eqNames: [String: EQPreset] = ["sl": .slEQ, "pure-voice": .pureVoice, "electric": .electricSound,
                                   "hifi": .hiFi, "ultra-bass": .ultraBass]

func usage() -> Never {
    print("""
    Usage: racekit-demo status | listen [seconds] | noise <\(noiseNames.keys.sorted().joined(separator: "|"))> \
    | eq <\(eqNames.keys.sorted().joined(separator: "|"))> | slots | slot-test <1-4> | slot-select <1-4> | peq-long | bridge [--host a] [--port p]
           [--rfcomm: classic RFCOMM instead of GATT]
    """)
    exit(2)
}

func timestamp() -> String {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    return f.string(from: Date())
}

@MainActor
func summary(_ s: BudsSession) {
    if let b = s.battery {
        func f(_ l: Level) -> String { "\(l.percent) %\(l.charging ? " (charging)" : "")" }
        print("Battery:       L \(f(b.left)) · R \(f(b.right)) · Case \(f(b.caseLevel)) · lid \(b.lidOpen ? "open" : "closed")")
    }
    print("Noise Control: \(s.noiseControl?.displayName ?? "?")")
    print("ANC filter:    \(s.settings?.ancFilter?.displayName ?? "?")")
    print("EQ-Preset:     \(s.eqPreset?.displayName ?? s.eqSelection.map { "custom slot \($0 - 5)" } ?? "?")")
}

@MainActor @discardableResult
func printSlots(_ s: BudsSession) async throws -> [CustomSlot] {
    let slots = try await s.readSlots()
    print("EQ selection: \(s.eqSelection.map(String.init) ?? "?")")
    for slot in slots {
        let text: String
        switch slot.content {
        case .empty: text = "free"
        case .flat: text = "flat (free)"
        case .unknown: text = "in use, unknown format"
        case .bands(let b): text = b.filter { $0.gain != 0 }.map { "\(Int($0.frequency)) Hz \($0.gain) dB Q \($0.q)" }.joined(separator: ", ")
        }
        print("Slot \(slot.index + 1) [selection \(slot.selection.map(String.init) ?? "-")]: \(text)")
    }
    return slots
}

@MainActor
func run() async -> Int32 {
    let rfcommOnly = CommandLine.arguments.contains("--rfcomm")
    let args = Array(CommandLine.arguments.dropFirst()).filter { $0 != "--rfcomm" }
    guard let cmd = args.first else { usage() }
    if cmd == "bridge" { await runBridge(Array(args.dropFirst())) }

    let link = MacRaceLink()
    link.rfcommOnly = rfcommOnly
    let session = BudsSession(transport: link)
    session.keepAliveInterval = .zero
    session.onLog = { e in
        let hex = e.bytes.isEmpty ? "" : "\n               \(hexString(e.bytes))"
        print("\(timestamp())  \(e.direction.rawValue.padding(toLength: 4, withPad: " ", startingAt: 0)) \(e.text)\(hex)")
    }
    link.onStateChange = { state in print("\(timestamp())  LINK \(state)") }
    link.start()

    // Wait for the link (permission prompt, retrieve/scan, service discovery).
    for _ in 0..<200 where !link.isReady {
        try? await Task.sleep(for: .milliseconds(100))
    }
    guard link.isReady else {
        print("No connection after 20 s. Is Flycc closed? Bluetooth permission for Terminal?")
        return 1
    }

    do {
        try await session.refresh()
        switch cmd {
        case "status":
            break
        case "listen":
            let seconds = args.count > 1 ? Double(args[1]) ?? 60 : 60
            print("Listening for \(Int(seconds)) s …")
            try await Task.sleep(for: .seconds(seconds))
        case "noise":
            guard args.count > 1, let n = noiseNames[args[1]] else { usage() }
            try await session.setNoiseControl(n)
            print("✓ Noise Control = \(n.displayName) (read back)")
        case "eq":
            guard args.count > 1, let p = eqNames[args[1]] else { usage() }
            try await session.setEQPreset(p)
            print("✓ EQ-Preset = \(p.displayName) (read back)")
        case "slots":
            try await printSlots(session)
        case "slot-test":
            guard args.count > 1, let n = Int(args[1]), (1...PEQSlots.count).contains(n) else { usage() }
            let slots = try await printSlots(session)
            guard slots[n - 1].content.isFree else {
                print("Slot \(n) is in use, test only on a free slot.")
                return 1
            }
            let before = slots.first { $0.selection != nil && $0.selection == session.eqSelection }
            let test = PEQSlots.flatBands.map { PEQBand(frequency: $0.frequency, gain: $0.frequency == 1000 ? 6 : 0, q: 2) }
            try await session.saveSlot(n - 1, bands: test, masterGain: -4)
            print("✓ Slot \(n) saved and active (both buds read back), listen for 8 s …")
            try await printSlots(session)
            try await Task.sleep(for: .seconds(8))
            try await session.resetSlot(n - 1)
            if let before { try await session.selectSlot(before.index) }
            print("✓ Slot \(n) flat again\(before.map { ", slot \($0.index + 1) active again" } ?? "")")
            try await printSlots(session)
        case "peq-long":
            // The frame size the Max V3 TB left unanswered as one write: the function test's bass boost padded to the
            // full 10 bands. Checks that a long frame sent in pieces is acked and heard.
            let bands = [PEQBand(frequency: 80, gain: 9, q: 0.8)]
                + [250, 500, 1000, 2000, 3000, 4000, 6000, 8000, 12000].map { PEQBand(frequency: Double($0), gain: 0, q: 1.4) }
            let size = try FlyccCommand.realtimePEQ(bands, masterGain: -6).count
            let preset = session.eqPreset, selection = session.eqSelection
            print("Sending a \(size)-byte live EQ (+9 dB at 80 Hz) …")
            try await session.setCustomEQ(bands, masterGain: -6)
            print("✓ Acked (\(link.linkInfo ?? "no link info")). Bass boost for 8 s …")
            try await Task.sleep(for: .seconds(8))
            if let preset {
                try await session.setEQPreset(preset)
            } else if let selection, selection >= 6 {
                _ = try await session.readSlots()   // selectSlot needs the slot table
                try await session.selectSlot(selection - 6)
            }
            print("✓ EQ restored")
        case "slot-select":
            guard args.count > 1, let n = Int(args[1]), (1...PEQSlots.count).contains(n) else { usage() }
            try await printSlots(session)
            try await session.selectSlot(n - 1)
            print("✓ Slot \(n) active (read back)")
        default:
            usage()
        }
        print("")
        summary(session)
        link.stop()
        return 0
    } catch {
        print("Error: \(error)")
        link.stop()
        return 1
    }
}

exit(await run())
#else
print("racekit-demo only runs on macOS.")
#endif
