import RaceKit
import SwiftUI

/// What the help page says about each topic. Rules for new texts: no promises, nothing taken over from Apple's own help without
/// having seen it on clones, and "unknown" where the cause is unknown.
struct HelpTip: Identifiable {
    enum Action {
        case guide(HelpGuide), compare, describe, cleanBass, battery, studio(Studio)
    }

    let id = UUID()
    let text: LocalizedStringKey
    let origin: HelpOrigin
    var action: Action?

    init(_ text: LocalizedStringKey, _ origin: HelpOrigin, _ action: Action? = nil) {
        self.text = text
        self.origin = origin
        self.action = action
    }
}

/// Pages of AirReps Studio, for what FlyEQ cannot check or change. Never a link to one firmware.
enum Studio {
    case broken, pair, popup, help

    var url: URL {
        URL(string: "https://studio.airpodsreplicas.com/" + { switch self {
        case .broken: "?goal=broken"
        case .pair: "?goal=pair"
        case .popup: "?goal=popup"
        case .help: "?tab=help"
        } }())!
    }
}

enum HelpGroup: CaseIterable, Identifiable {
    case sound, connection, controls, power

    var id: Self { self }
    var title: LocalizedStringKey {
        switch self {
        case .sound: "Sound"
        case .connection: "Connection"
        case .controls: "Controls"
        case .power: "Battery and Case"
        }
    }
    var topics: [HelpTopic] {
        switch self {
        case .sound: [.tone, .oddBass, .weakSeal, .oneSide, .noise, .quiet, .microphone, .delay]
        case .connection: [.pairing, .dropouts, .switching, .popup, .iCloud]
        case .controls: [.deadButtons, .crownDirection, .pausing, .eqGone]
        case .power: [.battery, .charging, .sleep]
        }
    }
}

extension HelpTopic {
    var title: LocalizedStringKey {
        switch self {
        case .tone: "Too Shrill, Too Dull"
        case .oddBass: "The Bass Sounds Odd"
        case .weakSeal: "Little Bass, Weak Noise Cancelling"
        case .oneSide: "One Side Louder or Silent"
        case .noise: "Hiss, Crackling, Buzzing"
        case .quiet: "Too Quiet or No Sound"
        case .microphone: "Others Hear Me Badly"
        case .delay: "Sound Comes Too Late"
        case .pairing: "They Do Not Connect"
        case .dropouts: "Sound Cuts Out"
        case .switching: "They Jump Between Devices"
        case .popup: "No Pop-up on the iPhone"
        case .iCloud: "iCloud and Firmware"
        case .deadButtons: "Buttons Do Not React"
        case .crownDirection: "The Crown Turns the Wrong Way"
        case .pausing: "Music Stops by Itself"
        case .battery: "The Battery Drains Fast"
        case .charging: "They Do Not Charge or Turn On"
        case .sleep: "They Stay On in the Case"
        case .eqGone: "My EQ Is Gone"
        }
    }

    var symbol: String {
        switch self {
        case .tone: "slider.vertical.3"
        case .oddBass: "speaker.wave.2.fill"
        case .weakSeal: "ear"
        case .oneSide: "circle.lefthalf.filled"
        case .noise: "waveform.path"
        case .quiet: "speaker.fill"
        case .microphone: "mic.fill"
        case .delay: "clock.fill"
        case .pairing: "link"
        case .dropouts: "wifi.exclamationmark"
        case .switching: "arrow.left.arrow.right"
        case .popup: "rectangle.bottomthird.inset.filled"
        case .iCloud: "icloud.fill"
        case .deadButtons: "hand.tap.fill"
        case .crownDirection: "digitalcrown.arrow.counterclockwise.fill"
        case .pausing: "pause.fill"
        case .battery: "battery.25percent"
        case .charging: "bolt.fill"
        case .sleep: "moon.zzz.fill"
        case .eqGone: "slider.horizontal.below.square.filled.and.square"
        }
    }

    var tips: [HelpTip] {
        switch self {
        case .tone: [
            HelpTip("Say in your own words how it should sound. FlyEQ turns it into an EQ, and you can take every change back.", .general, .describe),
            HelpTip("If it suddenly sounds dull, check how they sit first. Without a seal, bass and voices get thin.", .general, .guide(.fit)),
        ]
        case .oddBass: [
            HelpTip("The Max V3 TB holds loud bass back by itself. Then the bass pumps or gets weaker as you turn it up. Clean Bass keeps your EQs below that point.", .experience, .cleanBass),
            HelpTip("Try a quieter volume, or an EQ with less bass. If it only happens when loud, that limit is the likely reason.", .general),
            HelpTip("Bass that is missing altogether often comes from the fit.", .general, .guide(.fit)),
        ]
        case .weakSeal: [
            HelpTip("Slide the arms in until the cushions lie close all around. They sit much tighter then.", .experience, .guide(.fit)),
            HelpTip("Glasses, thick hair and worn cushions let sound in and bass out.", .general),
            HelpTip("If it has always been this way, it may simply be all these headphones can do.", .general),
        ]
        case .oneSide: [
            HelpTip("A short listening test finds out whether it is the headphones, the fit or the device. FlyEQ also compares what both ear cups have stored.", .read, .compare),
            HelpTip("A live EQ once reached only one ear cup, and one side was much louder. Saving the EQ to the headphones made both equal again.", .experience),
            HelpTip("If one side stays silent on every device, it is probably a defect no app can fix.", .general, .studio(.broken)),
        ]
        case .noise: [
            HelpTip("Listen in a quiet room with noise control off, with noise cancelling and with transparency. If it hisses only in transparency, it comes from the microphones: a lower transparency level can help.", .general),
            HelpTip("If it crackles with every device and in every mode, it is probably a defect.", .general, .studio(.broken)),
            HelpTip("If it only distorts when loud, turn it down or pick an EQ with less bass.", .general),
        ]
        case .quiet: [
            HelpTip("No sound at all: check that the sound really goes to the headphones, then turn up the device and the crown.", .general),
            HelpTip("Look for a volume limit in the device's settings for headphone safety.", .general),
            HelpTip("Clean Bass and strong EQs play quieter so that nothing distorts. Compare with a factory preset.", .general),
        ]
        case .microphone: [
            HelpTip("During a call the sound gets worse by design: Bluetooth then carries your voice as well.", .general),
            HelpTip("If Siri or dictation stops, try it with only one device connected.", .general),
            HelpTip("FlyEQ cannot test or change the microphones.", .general, .studio(.broken)),
        ]
        case .delay: [
            HelpTip("Video apps usually balance the delay, games do not. Bluetooth always has some.", .general),
            HelpTip("If it was better before, restart the app and connect the headphones again.", .general),
        ]
        case .pairing: [
            HelpTip("This order helped when the iPhone kept refusing them while the Mac still connected. Why it happens is unknown.", .experience, .guide(.reconnect)),
            HelpTip("For another device, use pairing mode.", .experience, .guide(.pairing)),
            HelpTip("Some older Max models need a firmware fix for iOS 26 and later. AirReps Studio shows whether there is one for yours.", .owners, .studio(.pair)),
        ]
        case .dropouts: [
            HelpTip("Turn off Bluetooth on every other device for a moment. If it stops then, two devices are in each other's way.", .general),
            HelpTip("Restart them in the case.", .general, .guide(.restart)),
            HelpTip("If it happens with every device and close to it, FlyEQ cannot find out more.", .general, .studio(.broken)),
        ]
        case .switching: [
            HelpTip("Turn off Bluetooth on the device you are not using. That is the only sure way.", .general),
            HelpTip("If one device no longer connects after a switch, connect both again in the right order.", .experience, .guide(.reconnect)),
        ]
        case .popup: [
            HelpTip("On newer iOS versions the pop-up does not appear for the Max V3 TB, although the headphones send their signal. It is known and has no fix yet.", .owners, .studio(.popup)),
            HelpTip("You can connect them in the Bluetooth settings all the same.", .general, .guide(.pairing)),
        ]
        case .iCloud: [
            HelpTip("FlyEQ installs no firmware. AirReps Studio explains what exists for which model.", .general, .studio(.help)),
            HelpTip("Careful: a Max cannot be recovered after a failed update. Do not install one to repair something, and never one for another model.", .owners),
            HelpTip("Removing them from one device can remove them from all devices of your account.", .experience),
        ]
        case .deadButtons: [
            HelpTip("Put them in the case for about 20 seconds. After an update they sometimes believe they are still in there and ignore everything.", .owners, .guide(.restart)),
            HelpTip("If that does not help, let them rest in the case for longer, then try the reset. It deletes all pairings.", .experience, .guide(.reset)),
        ]
        case .crownDirection: [
            HelpTip("The headphones store the direction themselves. FlyEQ shows it under More from the Earbuds, but cannot change it yet.", .read),
            HelpTip("AirReps Studio may be able to change it for your model.", .general, .studio(.help)),
        ]
        case .pausing: [
            HelpTip("Wear detection pauses when it thinks you took them off. Turn it off as a test, in the settings under Playback.", .general),
            HelpTip("Glasses and hair at the sensors can cause it too. Check the fit.", .general, .guide(.fit)),
            HelpTip("If wear detection does not react at all, restart them.", .owners, .guide(.restart)),
        ]
        case .battery: [
            HelpTip("FlyEQ keeps a log while they are connected. It shows how long they really last and whether that has changed.", .read, .battery),
            HelpTip("Noise cancelling and transparency use more than off.", .general),
            HelpTip("Make sure they fall asleep in the case, otherwise they go on draining.", .experience, .guide(.restart)),
            HelpTip("Batteries age. No app can bring back lost capacity.", .general),
        ]
        case .charging: [
            HelpTip("Try another cable, another charger and the other way round. Leave them plugged in for half an hour if they were completely empty.", .general),
            HelpTip("If nothing lights up after that, it is probably a defect.", .general, .studio(.broken)),
        ]
        case .sleep: [
            HelpTip("The magnets do not always catch. Take them out, lay them in flat and close the flap again. Often it works a moment later.", .experience, .guide(.restart)),
            HelpTip("They cannot be switched off any other way. Only after a good while in the case do they seem to be really off.", .experience),
        ]
        case .eqGone: [
            HelpTip("An EQ played live is gone once the headphones restart. Save it to the headphones and it stays, also without FlyEQ.", .experience),
            HelpTip("Your EQs are kept in FlyEQ either way. Open the equalizer and choose it again.", .general),
        ]
        }
    }
}
