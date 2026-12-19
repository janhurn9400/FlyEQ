import Foundation
import Testing
@testable import RaceKit

/// Which profile connected earbuds open.
struct DeviceProfileTests {
    let pro = DeviceProfile(name: "cc ultimate", linkIDs: ["ble:A"], bluetoothName: "cc ultimate", chip: "AB1571AM_Earbuds")
    let max = DeviceProfile(name: "Max", nameIsAuto: false, linkIDs: ["ble:B"], bluetoothName: "Max V3", chip: "AB1562E")

    @Test func knownLinkOpensItsProfile() {
        #expect(ProfileMatch.find(linkID: "ble:B", name: "renamed", chip: nil, in: [pro, max]) == .known(max.id))
    }

    @Test func sameLookingBudsOverAnotherTransportAreAsked() {
        #expect(ProfileMatch.find(linkID: "bt:aa:bb", name: "Max V3", chip: "AB1562E", in: [pro, max]) == .ask(max.id))
        // Same name on another chip is other earbuds.
        #expect(ProfileMatch.find(linkID: "bt:aa:bb", name: "Max V3", chip: "AB1571AM_Earbuds", in: [pro, max]) == .new)
        // Without the chip a name alone is not enough.
        #expect(ProfileMatch.find(linkID: "bt:aa:bb", name: "Max V3", chip: nil, in: [pro, max]) == .new)
    }

    @Test func dataFromBeforeProfilesGoesToTheFirstEarbuds() {
        let old = DeviceProfile(name: "My Earbuds")
        #expect(old.isUnclaimed)
        #expect(ProfileMatch.find(linkID: "ble:C", name: "x", chip: "AB1571AM", in: [old]) == .adopt(old.id))
        #expect(ProfileMatch.find(linkID: "ble:C", name: "x", chip: "AB1571AM", in: [pro]) == .new)
    }

    /// Older data whose factory tunings came from the in-ears must not go to headphones that connect first.
    @Test func dataFromBeforeProfilesWaitsForItsChip() {
        let old = DeviceProfile(name: "My Earbuds", chip: "AB1571AM_Earbuds")
        #expect(ProfileMatch.find(linkID: "ble:M", name: "Max V3", chip: "AB1562E", in: [old]) == .new)
        #expect(ProfileMatch.find(linkID: "ble:P", name: "cc ultimate", chip: "AB1571AM_Earbuds", in: [old]) == .adopt(old.id))
    }

    /// Gym and home pair: same chip, model and name. Each keeps its own profile.
    @Test func identicalPairsStayApart() {
        let home = DeviceProfile(name: "Home", linkIDs: ["ble:A"], bluetoothName: "cc ultimate", chip: "AB1571AM_Earbuds")
        // The second pair on the same transport has another id: other earbuds, a profile of their own.
        #expect(ProfileMatch.find(linkID: "ble:B", name: "cc ultimate", chip: "AB1571AM_Earbuds", in: [home]) == .new)
        let gym = DeviceProfile(name: "Gym", linkIDs: ["ble:B"], bluetoothName: "cc ultimate", chip: "AB1571AM_Earbuds")
        #expect(ProfileMatch.find(linkID: "ble:A", name: "cc ultimate", chip: "AB1571AM_Earbuds", in: [home, gym]) == .known(home.id))
        #expect(ProfileMatch.find(linkID: "ble:B", name: "cc ultimate", chip: "AB1571AM_Earbuds", in: [home, gym]) == .known(gym.id))
        // Over RFCOMM neither has an id yet: asked, never merged silently.
        #expect(ProfileMatch.find(linkID: "bt:x", name: "cc ultimate", chip: "AB1571AM_Earbuds", in: [home, gym]) == .ask(home.id))
    }

    /// After the phone forgot the earbuds: only profiles they can be are offered, the likeliest first.
    @Test func forgottenEarbudsAreOfferedOnlyFittingProfiles() {
        let gym = DeviceProfile(name: "Gym", linkIDs: ["ble:B"], bluetoothName: "Pro 2", chip: "AB1571AM_Earbuds")
        let home = DeviceProfile(name: "Home", linkIDs: ["ble:A"], bluetoothName: "cc ultimate", chip: "AB1571AM_Earbuds")
        let pro3 = DeviceProfile(name: "Pro 3", linkIDs: ["ble:D"], bluetoothName: "cc ultimate", chip: "AB1571AM_Earbuds")
        let all = [max, gym, home, pro3]
        let found = ProfileMatch.candidates(name: "cc ultimate", chip: "AB1571AM_Earbuds", model: "pro2-v53",
                                            in: all, models: [pro3.id: "pro3", home.id: "pro2-v53"])
        // No Max (other chip), no Pro 3 (other model); same name first.
        #expect(found.map(\.name) == ["Home", "Gym"])
        // A profile whose chip was never read is not offered to earbuds with a chip, and the other way round.
        let silent = DeviceProfile(name: "Silent", linkIDs: ["ble:S"], bluetoothName: "cc ultimate")
        #expect(!ProfileMatch.candidates(name: "cc ultimate", chip: "AB1571AM_Earbuds", model: nil, in: [silent]).contains(silent))
        #expect(ProfileMatch.candidates(name: "cc ultimate", chip: nil, model: nil, in: [silent]) == [silent])
        // Earbuds whose chip is not known yet go nowhere.
        #expect(ProfileMatch.candidates(name: "cc ultimate", chip: nil, model: nil, in: all).isEmpty)
    }

    @Test func decodesOlderEntries() throws {
        let json = #"{"id":"\#(UUID().uuidString)","name":"Old"}"#
        let p = try JSONDecoder().decode(DeviceProfile.self, from: Data(json.utf8))
        #expect(p.linkIDs.isEmpty && !p.hasSlots && !p.nameIsAuto)
    }
}
