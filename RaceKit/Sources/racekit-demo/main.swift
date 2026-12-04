// racekit-demo: try RaceKit's CoreBluetooth path from Terminal (macOS).
//
//   swift run racekit-demo status            read battery + settings
//   swift run racekit-demo listen [seconds]  stay connected, print everything
//   swift run racekit-demo noise <off|anc|transparency|adaptive>
//   swift run racekit-demo eq <sl|pure-voice|electric|hifi|ultra-bass>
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
    | eq <\(eqNames.keys.sorted().joined(separator: "|"))>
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
    print("EQ-Preset:     \(s.eqPreset?.displayName ?? "?")")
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
