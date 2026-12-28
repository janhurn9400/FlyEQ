import Foundation
import RaceKit

/// Earbuds connected that no profile knows yet, waiting for "Add".
struct NewEarbuds: Equatable {
    let linkID: String
    let bluetoothName: String
    let chip: String?
    /// "AB1571AM" for the card.
    let chipShort: String?
    /// The model, when the earbuds give it away or their chip has only one.
    let model: CloneModel?
    /// A profile these may belong to (same chip and name, reached another way): asked "Are these your …?".
    var suggestion: UUID? = nil
}

/// Device profiles: each pair of earbuds keeps its own EQs, Personal Tuning and factory tunings. Known earbuds open
/// their profile when they connect; new ones are offered ("Add"). Any profile can be opened and edited offline;
/// nothing is sent to earbuds while another profile is shown (`isReady` is false then).
extension AppModel {
    var currentProfile: DeviceProfile? { profiles.first { $0.id == currentProfileID } }

    /// The connected earbuds are the ones shown. False until their profile is known: in the moment between
    /// connecting and recognising them, a tap must not send another profile's EQ to them.
    var showsConnectedEarbuds: Bool {
        connectedProfileID != nil && connectedProfileID == currentProfileID
    }

    /// Earbuds are connected and recognised, but another profile is shown (or new earbuds wait for "Add").
    var viewsOtherThanConnected: Bool {
        session.isReady && transport.isReady
            && (newEarbuds != nil || (connectedProfileID != nil && connectedProfileID != currentProfileID))
    }

    /// The profile of the earbuds connected now, when it is not the one shown.
    var connectedProfile: DeviceProfile? {
        guard viewsOtherThanConnected, let connectedProfileID else { return nil }
        return profiles.first { $0.id == connectedProfileID }
    }

    /// Status line for a profile that is not connected.
    var offlineStatus: String {
        if newEarbuds != nil { return String(localized: "Not connected · new earbuds found") }
        if let other = connectedProfile { return String(localized: "Not connected · \(other.name) is connected") }
        if let seen = currentProfile?.lastSeen {
            return String(localized: "Not connected · last seen \(seen.formatted(.relative(presentation: .named)))")
        }
        return String(localized: "Not connected")
    }

    /// No earbuds added yet and none waiting to be added: the screens show how to connect them instead of controls.
    var hasNoEarbuds: Bool { profiles.isEmpty && newEarbuds == nil && !(session.isReady && transport.isReady) }

    /// Chip of the earbuds shown: read from them when connected, else what their profile remembers.
    var shownChipName: String? {
        if isReady { return session.chip?.name }
        // Never the chip of other earbuds connected while this profile is looked at.
        if viewsOtherThanConnected, let currentProfile { return currentProfile.chip }
        return currentProfile?.chip ?? session.chip?.name
    }

    // MARK: Connecting

    /// Finds the profile of the earbuds that just connected; switches to it, or offers new earbuds. True when the
    /// connected earbuds are the ones shown now.
    func resolveProfile() -> Bool {
        let name = linkName ?? String(localized: "Earbuds")
        // Demo mode has no link id; the name stands in. A real link always has one when it is ready: without it,
        // nothing is recognised (two identical pairs would share "name:…").
        guard let linkID = linkDeviceID ?? (link == nil ? "name:\(name)" : nil) else { return false }
        let chip = session.chip?.name
        let match = ProfileMatch.find(linkID: linkID, name: name, chip: chip, in: profiles)
        switch match {
        case .known(let id), .adopt(let id):
            updateProfile(id) { p in
                // The profile from older data ("My Earbuds") takes the earbuds' name when they claim it.
                if p.nameIsAuto || p.isUnclaimed { p.name = name; p.nameIsAuto = true }
                if !p.linkIDs.contains(linkID) { p.linkIDs.append(linkID) }
                p.bluetoothName = name
                if let chip { p.chip = chip }
                p.firmware = session.chip?.firmware ?? p.firmware
                p.lastSeen = .now
            }
            connectedProfileID = id
            newEarbuds = nil
            guard currentProfileID != id else { return true }
            if isEditing || isBusyWithEarbuds {
                // Not under an open editor or a running test: offered instead.
                switchOffer = id
                return false
            }
            switchProfile(id)  // starts what connecting does
            return false
        case .new, .ask:
            connectedProfileID = nil
            let candidates = CloneModels.candidates(chipName: chip)
            var new = NewEarbuds(linkID: linkID, bluetoothName: name, chip: chip, chipShort: session.chip?.shortName,
                                 model: detectedModel ?? (candidates.count == 1 ? candidates[0] : nil))
            // Earbuds the phone forgot and paired again look new: the best fitting profile is suggested. Only one
            // they may be assigned to, so "Yes" always works.
            let fitting = profiles(for: new)
            if case .ask(let id) = match, fitting.contains(where: { $0.id == id }) {
                new.suggestion = id
            } else {
                new.suggestion = fitting.first?.id
            }
            newEarbuds = new
            return false
        }
    }

    /// The connected earbuds' features, so their profile shows the same controls offline.
    func rememberCapabilities() {
        guard isReady, let id = connectedProfileID else { return }
        let presets = availablePresets.count
        let slots = session.customSlots != nil
        let detected = detectedModel?.id
        let color = reportedColor?.rawValue
        updateProfile(id) { p in
            p.presetCount = presets
            p.hasSlots = slots
            p.detectedModel = detected
            if let color { p.reportedColor = color }
            p.lastSeen = .now
        }
    }

    /// The link lost the earbuds: forget which profile they had (the shown one stays).
    func earbudsGone() {
        bassFix.disconnected()
        connectedProfileID = nil
        newEarbuds = nil
        switchOffer = nil
    }

    // MARK: Profiles

    /// Adds the new earbuds as a profile under `name` and shows it.
    func addNewEarbuds(name: String) {
        guard let new = newEarbuds else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = DeviceProfile(name: trimmed.isEmpty ? new.bluetoothName : String(trimmed.prefix(40)),
                                    nameIsAuto: trimmed.isEmpty || trimmed == new.bluetoothName,
                                    linkIDs: [new.linkID], bluetoothName: new.bluetoothName, chip: new.chip,
                                    firmware: session.chip?.firmware, lastSeen: .now)
        // EQs imported before any earbuds were added (kept without a profile) go to the first ones.
        if profiles.isEmpty { profileStore.copyUnassignedData(to: profile.id) }
        profiles.append(profile)
        newEarbuds = nil
        connectedProfileID = profile.id
        switchProfile(profile.id)
    }

    /// The new earbuds are ones a profile already has (e.g. after pairing them again): they open that profile.
    func assignNewEarbuds(to id: UUID) {
        // Never onto a profile of another chip or model (a Max profile on in-ears).
        guard let new = newEarbuds, profiles(for: new).contains(where: { $0.id == id }) else { return }
        updateProfile(id) { p in
            if !p.linkIDs.contains(new.linkID) { p.linkIDs.append(new.linkID) }
            p.bluetoothName = new.bluetoothName
            if let chip = new.chip { p.chip = chip }
            p.lastSeen = .now
        }
        newEarbuds = nil
        connectedProfileID = id
        switchProfile(id)
    }

    /// The profiles `new` may be assigned to: same chip, same model when both are known; likeliest first.
    func profiles(for new: NewEarbuds) -> [DeviceProfile] {
        var models: [UUID: String] = [:]
        for p in profiles {
            let key = CloneModels.key(chipName: p.chip).map { "cloneModel.\($0)@\(p.id.uuidString)" }
            let picked = key.flatMap { UserDefaults.standard.string(forKey: $0) }
                .flatMap { CloneModels.model(id: $0) != nil ? $0 : nil }
            if let m = picked ?? p.detectedModel { models[p.id] = m }
        }
        return ProfileMatch.candidates(name: new.bluetoothName, chip: new.chip, model: new.model?.id,
                                       in: profiles, models: models)
    }

    /// The name the card suggests: the model or Bluetooth name, with a number when a profile has it already
    /// (two identical pairs: "Pro 3", "Pro 3 (2)").
    func suggestedName(for new: NewEarbuds) -> String {
        let base = new.model?.name ?? new.bluetoothName
        let taken = Set(profiles.map(\.name))
        guard taken.contains(base) else { return base }
        return (2...99).lazy.map { "\(base) (\($0))" }.first { !taken.contains($0) } ?? base
    }

    /// Something is being written to or played on the earbuds for the profile shown (a slot write, a preview, the
    /// hearing test): the profile cannot be switched until it is done, so its result lands in the right profile.
    var isBusyWithEarbuds: Bool { pendingSlot != nil || preview != nil || hearingSuspended }

    /// Shows another profile. Nothing is sent: its earbuds get their EQ when they connect.
    func switchProfile(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }), !isBusyWithEarbuds || id == currentProfileID else { return }
        if id != currentProfileID, undoOffer != nil {
            // The undo ends with the switch. Freeing a deleted EQ's slot comes first, while its earbuds are shown.
            dismissUndo()
            if isBusyWithEarbuds {
                Task {
                    for _ in 0..<100 where isBusyWithEarbuds { try? await Task.sleep(for: .milliseconds(100)) }
                    switchProfile(id)
                }
                return
            }
        }
        switchOffer = nil
        let wasShown = currentProfileID == id
        if !wasShown { discardUntouchedDrafts() }  // its editor closes with the switch
        currentProfileID = id
        if !wasShown { loadProfileData() }
        // Back on the connected earbuds: read what they play and their slots again.
        if connectedProfileID == id { startProfileSession() }
    }

    func renameProfile(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        updateProfile(id) { p in
            p.name = String(trimmed.prefix(40))
            p.nameIsAuto = false
        }
    }

    /// The colour the user picked for the headphones shown; nil = the one they report.
    var pickedColor: HeadsetColor? {
        get { currentProfile?.color.flatMap(HeadsetColor.init) }
        set { if let currentProfileID { updateProfile(currentProfileID) { $0.color = newValue?.rawValue } } }
    }

    /// What the connected headphones report.
    var reportedColor: HeadsetColor? {
        guard isReady else { return nil }
        return session.settings.flatMap { HeadsetColor(settings: $0.raw, info: session.deviceInfo) }
    }

    var canWriteColor: Bool { canWrite && hasBassLimiter && session.canSetHeadsetColor }
    var colorBeforeChange: HeadsetColor? { currentProfile?.originalColor.flatMap(HeadsetColor.init) }

    /// Writes the real colour to the headphones; returns what went wrong. The old one is kept in the profile first.
    func writeColor(_ color: HeadsetColor) async -> String? {
        guard canWriteColor, !isWritingColor, let id = connectedProfileID, let before = reportedColor else {
            return String(localized: "Connect your headphones to change their color.")
        }
        isWritingColor = true
        defer { isWritingColor = false }
        updateProfile(id) { p in if p.originalColor == nil { p.originalColor = before.rawValue } }
        do {
            try await session.setHeadsetColor(color)
        } catch {
            return Self.message(for: error)
        }
        updateProfile(id) { p in
            p.reportedColor = color.rawValue
            p.color = nil  // the headphones say it themselves now
        }
        return nil
    }

    /// The colour to show, for headphones only: picked, reported now, or reported last time.
    var budsColor: HeadsetColor? {
        guard isHeadphones else { return nil }
        return pickedColor ?? reportedColor ?? currentProfile?.reportedColor.flatMap(HeadsetColor.init)
    }

    /// The profile of connected earbuds stays (it would come back as new earbuds at once).
    func canDeleteProfile(_ id: UUID) -> Bool { id != connectedProfileID }

    /// Deletes a profile with its EQs and tuning; shows another one (or none) afterwards.
    func deleteProfile(_ id: UUID) {
        // While a test or preview runs the shown profile stays: nothing could be shown in its place.
        guard canDeleteProfile(id), currentProfileID != id || !isBusyWithEarbuds else { return }
        profiles.removeAll { $0.id == id }
        profileStore.removeData(of: id)
        batteryLog.remove(device: "profile:\(id.uuidString)")
        let suffix = "@\(id.uuidString)"
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("cloneModel.") && key.hasSuffix(suffix) {
            UserDefaults.standard.removeObject(forKey: key)
        }
        guard currentProfileID == id else { return }
        if let next = connectedProfileID ?? profiles.first?.id {
            switchProfile(next)
        } else {
            dismissUndo()
            currentProfileID = nil
            loadProfileData()
        }
    }

    private func updateProfile(_ id: UUID, _ change: (inout DeviceProfile) -> Void) {
        guard let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        var p = profiles[i]
        change(&p)
        if p != profiles[i] { profiles[i] = p }
    }
}
