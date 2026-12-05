// racekit-demo: try RaceKit's CoreBluetooth path from Terminal (macOS).
//
//   swift run racekit-demo status            read battery + settings
//   swift run racekit-demo listen [seconds]  stay connected, print everything
//   swift run racekit-demo noise <off|anc|transparency|adaptive>
//   swift run racekit-demo eq <sl|pure-voice|electric|hifi|ultra-bass>
//   swift run racekit-demo slots             read the four custom EQ slots (read only)
//   swift run racekit-demo slot-test <1-4>   save 1 kHz +6 dB (master -4 dB) to a free slot, hold 8 s, reset it to flat
//   swift run racekit-demo slot-select <1-4> activate a saved custom slot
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
    | eq <\(eqNames.keys.sorted().joined(separator: "|"))> | slots | slot-test <1-4> | slot-select <1-4>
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
        func f(_ l: Level) -> String { "\(l.percent) %\(l.charging ? " (lädt)" : "")" }
        print("Akku:          L \(f(b.left)) · R \(f(b.right)) · Case \(f(b.caseLevel)) · Deckel \(b.lidOpen ? "offen" : "zu")")
    }
    print("Noise Control: \(s.noiseControl?.displayName ?? "?")")
    print("ANC-Filter:    \(s.settings?.ancFilter?.displayName ?? "?")")
    print("EQ-Preset:     \(s.eqPreset?.displayName ?? s.eqSelection.map { "Custom-Platz \($0 - 5)" } ?? "?")")
}

@MainActor @discardableResult
func printSlots(_ s: BudsSession) async throws -> [CustomSlot] {
    let slots = try await s.readSlots()
    print("EQ-Auswahl: \(s.eqSelection.map(String.init) ?? "?")")
    for slot in slots {
        let text: String
        switch slot.content {
        case .empty: text = "frei"
        case .flat: text = "flach (frei)"
        case .unknown: text = "belegt, unbekanntes Format"
        case .bands(let b): text = b.filter { $0.gain != 0 }.map { "\(Int($0.frequency)) Hz \($0.gain) dB Q \($0.q)" }.joined(separator: ", ")
        }
        print("Platz \(slot.index + 1) [Auswahl \(slot.selection.map(String.init) ?? "-")]: \(text)")
    }
    return slots
}

@MainActor
func run() async -> Int32 {
    let args = Array(CommandLine.arguments.dropFirst())
    guard let cmd = args.first else { usage() }

    let link = CoreBluetoothLink()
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
        print("Keine Verbindung nach 20 s. Flycc beendet? Bluetooth-Berechtigung für Terminal?")
        return 1
    }

    do {
        try await session.refresh()
        switch cmd {
        case "status":
            break
        case "listen":
            let seconds = args.count > 1 ? Double(args[1]) ?? 60 : 60
            print("Höre \(Int(seconds)) s zu …")
            try await Task.sleep(for: .seconds(seconds))
        case "noise":
            guard args.count > 1, let n = noiseNames[args[1]] else { usage() }
            try await session.setNoiseControl(n)
            print("✓ Noise Control = \(n.displayName) (zurückgelesen)")
        case "eq":
            guard args.count > 1, let p = eqNames[args[1]] else { usage() }
            try await session.setEQPreset(p)
            print("✓ EQ-Preset = \(p.displayName) (zurückgelesen)")
        case "slots":
            try await printSlots(session)
        case "slot-test":
            guard args.count > 1, let n = Int(args[1]), (1...PEQSlots.count).contains(n) else { usage() }
            let slots = try await printSlots(session)
            guard slots[n - 1].content.isFree else {
                print("Platz \(n) ist belegt, Test nur auf einem freien Platz.")
                return 1
            }
            let before = slots.first { $0.selection != nil && $0.selection == session.eqSelection }
            let test = PEQSlots.flatBands.map { PEQBand(frequency: $0.frequency, gain: $0.frequency == 1000 ? 6 : 0, q: 2) }
            try await session.saveSlot(n - 1, bands: test, masterGain: -4)
            print("✓ Platz \(n) gespeichert und aktiv (beide Buds zurückgelesen), 8 s hören …")
            try await printSlots(session)
            try await Task.sleep(for: .seconds(8))
            try await session.resetSlot(n - 1)
            if let before { try await session.selectSlot(before.index) }
            print("✓ Platz \(n) wieder flach\(before.map { ", Platz \($0.index + 1) wieder aktiv" } ?? "")")
            try await printSlots(session)
        case "slot-select":
            guard args.count > 1, let n = Int(args[1]), (1...PEQSlots.count).contains(n) else { usage() }
            try await printSlots(session)
            try await session.selectSlot(n - 1)
            print("✓ Platz \(n) aktiv (zurückgelesen)")
        default:
            usage()
        }
        print("")
        summary(session)
        link.stop()
        return 0
    } catch {
        print("Fehler: \(error)")
        link.stop()
        return 1
    }
}

exit(await run())
#else
print("racekit-demo läuft nur unter macOS.")
#endif
