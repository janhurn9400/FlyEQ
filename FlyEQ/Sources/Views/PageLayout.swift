import Foundation

/// Everything that adds or removes rows on the overview, the equalizer page, the Mac menu and the settings. These
/// pages animate on it as a whole: an animation inside a card reaches only the card, and what stands below it would
/// jump to its new place while the card still grows.
struct PageLayout: Equatable {
    var notes: [String?]
    var flags: [Bool]
    var banner: [UUID?]
    var newEarbuds: NewEarbuds?
    var eqs: [[UUID]]
    var counts: [Int]
}

extension AppModel {
    var pageLayout: PageLayout {
        PageLayout(notes: [hint, readOnlyNotice, experimentalNotice, errorMessage],
                   flags: [isReady, session.isSilent, settings == nil, isUnsupported, hasNoEarbuds, offersUnknownReport,
                           suggestsBassFix, viewsOtherThanConnected, noiseControl == .anc, hearing == nil],
                   banner: [connectedProfile?.id, switchOffer],
                   newEarbuds: newEarbuds,
                   eqs: [budsEQs.map(\.id), appOnlyEQs.map(\.id)],
                   counts: [unknownSlots.count, availablePresets.count, slotsWithOldTuning.count])
    }
}
