import RaceKit
import SwiftUI

/// The step-by-step guides on the help page. How long to hold which button was tried out on the maintainer's Max V3 TB; no
/// manual says it (docs/protocol.md, "Buttons of the Max V3 TB").
enum HelpGuide: String, CaseIterable, Identifiable {
    case restart, reset, pairing, reconnect, fit

    var id: Self { self }

    struct Step {
        enum Picture: Equatable {
            /// On their way into the case, or out of it.
            case intoCase, outOfCase
            /// Close to the ear cup with the controls; what is held lights up.
            case hold([GuideScene.Control])
            case whole, slideIn, pressOn
            /// The two devices around the headphones: what is on and connected.
            case devices(mac: Device, phone: Device)
        }
        enum Device { case off, removed, waiting, connected }

        let title: LocalizedStringKey
        let text: LocalizedStringKey
        let picture: Picture
        /// Something to hold or wait for that FlyEQ counts along.
        var seconds: Int?
    }

    var title: LocalizedStringKey {
        switch self {
        case .restart: "Restart"
        case .reset: "Reset"
        case .pairing: "Pairing Mode"
        case .reconnect: "Connect iPhone and Mac Again"
        case .fit: "Check the Fit"
        }
    }

    /// What it can help with, on its card.
    var purpose: LocalizedStringKey {
        switch self {
        case .restart: "When a button, noise cancelling or wear detection stops reacting"
        case .reset: "When pairing fails again and again"
        case .pairing: "For a new device"
        case .reconnect: "When one of them refuses to connect"
        case .fit: "When bass or noise cancelling seems weak"
        }
    }

    var origin: HelpOrigin {
        switch self {
        case .restart: .owners
        case .reset, .pairing, .reconnect, .fit: .experience
        }
    }

    var steps: [Step] {
        switch self {
        case .restart: [
            Step(title: "Put Them in the Case", text: "Lay them in flat and close the flap. The magnets send them to sleep, and sometimes they do not catch at once: take them out and lay them in again.", picture: .intoCase, seconds: 20),
            Step(title: "Take Them Out", text: "They start again and connect by themselves. After a firmware update they sometimes ignore buttons, noise cancelling and wear detection until they have been in the case once.", picture: .outOfCase),
        ]
        case .reset: [
            Step(title: "Hold Both", text: "Hold the crown and the noise button together for about 10 seconds. You hear them disconnect, then they start again.", picture: .hold([.button, .crown]), seconds: 10),
            Step(title: "Pair Them Again", text: "All pairings are deleted, and they show up under their original name. Remove them from the Bluetooth list of your devices first, then pair them like new ones.", picture: .whole),
            Step(title: "If Nothing Happens", text: "The reset does not work every time. Let them rest in the case for a good while, then try again.", picture: .intoCase),
        ]
        case .pairing: [
            Step(title: "Hold the Noise Button", text: "Hold it for about 5 seconds until the light at the bottom blinks green. It works best right after you took them out of the case.", picture: .hold([.button]), seconds: 5),
            Step(title: "Choose Them", text: "Open the Bluetooth settings on the device you want to connect and choose your headphones there.", picture: .whole),
        ]
        case .reconnect: [
            Step(title: "Turn Off Bluetooth on the Mac", text: "Leave it off until the last step. Otherwise the Mac takes the headphones first.", picture: .devices(mac: .off, phone: .waiting)),
            Step(title: "Forget Them on the iPhone", text: "In the iPhone's Bluetooth settings, tap the info button next to your headphones and remove them.", picture: .devices(mac: .off, phone: .removed)),
            Step(title: "Reset the Headphones", text: "Hold the crown and the noise button together for about 10 seconds until you hear them disconnect.", picture: .hold([.button, .crown]), seconds: 10),
            Step(title: "Pair the iPhone First", text: "Hold the noise button for about 5 seconds, then choose the headphones in the iPhone's Bluetooth settings.", picture: .devices(mac: .off, phone: .connected)),
            Step(title: "Now the Mac", text: "Turn its Bluetooth on again and wait a moment. It often connects by itself, or asks first. Do not remove them from one of the devices afterwards: iCloud passes that on to the others.", picture: .devices(mac: .connected, phone: .connected)),
        ]
        case .fit: [
            Step(title: "Slide the Arms In", text: "Push them in until both cushions lie close all around your ears. Do not bend the headband.", picture: .slideIn),
            Step(title: "Press Lightly", text: "Play music with bass and press both ear cups on gently. If the bass gets much fuller, they did not seal: glasses, hair or worn cushions are the usual reasons.", picture: .pressOn),
        ]
        }
    }
}

/// Where a tip comes from. It stands under every one of them, so nobody takes an experience for a promise.
enum HelpOrigin {
    case experience, owners, general, read

    var title: LocalizedStringKey {
        switch self {
        case .experience: "Experience of FlyEQ's developer with a Max V3 TB"
        case .owners: "Reported by other owners"
        case .general: "General tip"
        case .read: "Read by FlyEQ"
        }
    }
    var symbol: String {
        switch self {
        case .experience: "person.fill"
        case .owners: "person.2.fill"
        case .general: "lightbulb.fill"
        case .read: "dot.radiowaves.left.and.right"
        }
    }
}

struct HelpOriginLabel: View {
    let origin: HelpOrigin

    var body: some View {
        Label(origin.title, systemImage: origin.symbol)
            .font(.app(.caption))
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
    }
}
