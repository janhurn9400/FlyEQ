import Foundation
import RaceKit

/// The device profiles and which one is shown, in the same defaults as the EQs (`CustomEQStore`: demo mode keeps its
/// own). Each profile's EQs, Personal Tuning and factory tunings sit under keys ending in `@<profile id>`.
struct ProfileStore {
    private let profilesKey = "deviceProfiles.v1"
    private let currentKey = "currentProfile.v1"
    /// Set once the data from before profiles was looked at, so it is never taken over twice (e.g. after the user
    /// deleted every profile).
    private let migratedKey = "deviceProfiles.migrated"

    /// Where EQs imported before any earbuds were added are kept; the first earbuds added take them
    /// (`copyUnassignedData`). Not the keys of the old app versions, which stay as they were.
    static let unassigned = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    var defaults: UserDefaults { CustomEQStore().defaults }

    func load() -> [DeviceProfile] {
        guard let data = defaults.data(forKey: profilesKey),
              let list = try? JSONDecoder().decode([DeviceProfile].self, from: data) else { return [] }
        return list
    }

    func save(_ list: [DeviceProfile]) {
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: profilesKey) }
    }

    var currentID: UUID? {
        get { defaults.string(forKey: currentKey).flatMap(UUID.init(uuidString:)) }
        nonmutating set { defaults.set(newValue?.uuidString, forKey: currentKey) }
    }

    /// App versions without profiles kept one set of EQs for every pair: when there is anything, it becomes one
    /// profile that the first earbuds to connect take over (`ProfileMatch.adopt`). The old keys stay, so an older
    /// version still finds its data.
    func migrateIfNeeded() -> [DeviceProfile] {
        let list = load()
        let done = defaults.bool(forKey: migratedKey)
        defaults.set(true, forKey: migratedKey)
        guard list.isEmpty, !done else { return list }
        let old = CustomEQStore()
        let hasData = CustomEQStore.profileKeys.contains { defaults.object(forKey: $0) != nil }
        guard hasData else { return [] }
        // The factory tunings' owner ("<chip> <firmware>") tells which earbuds the EQs were made with.
        let chip = defaults.string(forKey: old.key("stockCurves.owner"))?.split(separator: " ").first.map(String.init)
        let profile = DeviceProfile(name: String(localized: "My Earbuds"), chip: chip)
        copy(from: old, to: CustomEQStore(profile: profile.id))
        // The model picked per chip goes to this profile (the picker keeps it per profile now).
        let standard = UserDefaults.standard
        for (key, value) in standard.dictionaryRepresentation() where key.hasPrefix("cloneModel.") && !key.contains("@")
            && key != "cloneModel.huilian" {
            standard.set(value, forKey: "\(key)@\(profile.id.uuidString)")
        }
        save([profile])
        currentID = profile.id
        return [profile]
    }

    /// Moves what was kept without a profile (before any earbuds were added) to `id`.
    func copyUnassignedData(to id: UUID) {
        copy(from: CustomEQStore(profile: Self.unassigned), to: CustomEQStore(profile: id))
        removeData(of: Self.unassigned)
    }

    private func copy(from old: CustomEQStore, to new: CustomEQStore) {
        for key in CustomEQStore.profileKeys {
            if let value = defaults.object(forKey: old.key(key)) { defaults.set(value, forKey: new.key(key)) }
        }
    }

    /// Removes everything a profile kept.
    func removeData(of id: UUID) {
        let store = CustomEQStore(profile: id)
        for key in CustomEQStore.profileKeys { defaults.removeObject(forKey: store.key(key)) }
    }
}
