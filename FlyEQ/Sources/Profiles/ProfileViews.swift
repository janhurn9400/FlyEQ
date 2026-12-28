import RaceKit
import SwiftUI

/// The earbuds' name in the header; with profiles a native menu: switch, rename, delete, add earbuds.
struct ProfileMenu: View {
    @Environment(AppModel.self) private var model
    @State private var renaming: DeviceProfile?
    @State private var newName = ""
    @State private var deleting: DeviceProfile?
    @State private var addHelp = false

    var body: some View {
        if model.profiles.isEmpty {
            title
        } else {
            Menu {
                Picker(selection: Binding(get: { model.currentProfileID }, set: { if let id = $0 { model.switchProfile(id) } })) {
                    ForEach(model.profiles) { p in
                        Label {
                            Text(p.name)
                            Text(subtitle(p))
                        } icon: {
                            Image(systemName: model.symbol(for: p))
                        }
                        .tag(Optional(p.id))
                    }
                } label: { EmptyView() }
                .pickerStyle(.inline)
                .disabled(model.isBusyWithEarbuds)
                if let current = model.currentProfile {
                    Divider()
                    Button("Rename …", systemImage: "pencil") {
                        newName = current.name
                        renaming = current
                    }
                    if model.isHeadphones {
                        Picker("Color", systemImage: "paintpalette", selection: Binding(get: { model.budsColor }, set: { model.budsColor = $0 })) {
                            Text("None").tag(BudsColor?.none)
                            ForEach(BudsColor.allCases) { Text($0.title).tag(Optional($0)) }
                        }
                        .pickerStyle(.menu)
                    }
                    Button("Delete Profile …", systemImage: "trash", role: .destructive) { deleting = current }
                        .disabled(!model.canDeleteProfile(current.id))
                }
                Divider()
                Button("Add Earbuds …", systemImage: "plus") { addHelp = true }
            } label: {
                HStack(spacing: 4) {
                    title
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(Text("Earbuds: \(model.deviceName)"))
            .alert("Rename Earbuds", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $newName)
                Button("Rename") { if let p = renaming { model.renameProfile(p.id, to: newName) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Only in FlyEQ: the Bluetooth name of the earbuds stays.")
            }
            .confirmationDialog("Delete “\(deleting?.name ?? "")”?",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { p in
                Button("Delete Profile", role: .destructive) { model.deleteProfile(p.id) }
            } message: { _ in
                Text("Its EQs and Personal Tuning are removed from this device. EQs saved on the earbuds stay there.")
            }
            .alert("Add Earbuds", isPresented: $addHelp) {
                #if os(macOS)
                Button("Open Bluetooth Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
                }
                #endif
                Button("OK", role: .cancel) {}
            } message: {
                Text("Connect the other earbuds to this device in the Bluetooth settings. FlyEQ recognises them by itself and offers to add them.")
            }
        }
    }

    private var title: some View {
        Text(model.deviceName)
            .font(.app(.headline, weight: .demiBold))
            .lineLimit(1)
    }

    private func subtitle(_ p: DeviceProfile) -> String {
        if p.id == model.connectedProfileID { return String(localized: "Connected") }
        if let seen = p.lastSeen { return String(localized: "Last connected \(seen.formatted(.relative(presentation: .named)))") }
        return String(localized: "Not connected yet")
    }
}

/// Under the header: new earbuds to add, or the connected ones while another profile is shown.
struct ProfileBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let new = model.newEarbuds {
                NewEarbudsCard(new: new)
            } else if let id = model.switchOffer ?? model.connectedProfile?.id,
                      let p = model.profiles.first(where: { $0.id == id }) {
                HStack(spacing: 10) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .foregroundStyle(AppColor.accent)
                    Text("\(p.name) is connected")
                        .font(.app(.subheadline, weight: .medium))
                    Spacer(minLength: 0)
                    Button("Switch") { model.switchProfile(id) }
                        .glassButton()
                }
            }
        }
        .animation(.smooth, value: model.newEarbuds)
        .animation(.smooth, value: model.connectedProfileID)
    }
}

/// "New earbuds recognised": name them and add them, or say which profile they belong to.
struct NewEarbudsCard: View {
    @Environment(AppModel.self) private var model
    let new: NewEarbuds
    @State private var name = ""
    @State private var askedNo = false

    private var suggested: DeviceProfile? {
        guard !askedNo, let id = new.suggestion else { return nil }
        return model.profiles.first { $0.id == id }
    }

    private var title: String {
        if let suggested { return String(localized: "Are these your \(suggested.name)?") }
        return new.model.map { String(localized: "\($0.name) recognised") } ?? String(localized: "New earbuds recognised")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: new.model?.symbol ?? "earbuds")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(AppColor.accent)
                    .symbolEffect(.bounce, options: .nonRepeating, value: new)
                    .frame(width: 46, height: 46)
                    .appGlass(.regular, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.app(.headline, weight: .demiBold))
                    Text([new.bluetoothName, new.chipShort].compactMap { $0 }.joined(separator: " · "))
                        .font(.app(.footnote, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            if let suggested {
                // Same chip and name as these, reached another way: most likely the same pair, but two identical
                // pairs look alike, so the user says.
                HStack(spacing: 10) {
                    Button("Yes") { model.assignNewEarbuds(to: suggested.id) }
                        .prominentButton()
                    Button("No, New Earbuds") { askedNo = true }
                        .glassButton()
                }
            } else {
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.done)
                .onSubmit { model.addNewEarbuds(name: name) }
            HStack(spacing: 10) {
                Button("Add", systemImage: "plus") { model.addNewEarbuds(name: name) }
                    .prominentButton()
                let fitting = model.profiles(for: new)
                if !fitting.isEmpty {
                    Menu("Already Added") {
                        ForEach(fitting) { p in
                            Button(p.name) { model.assignNewEarbuds(to: p.id) }
                        }
                    }
                    .fixedSize()
                    .glassButton()
                }
            }
            }
            Text(suggested != nil
                 ? String(localized: "Same chip and model as this profile. If you paired them again (e.g. after forgetting them in the Bluetooth settings), they keep their EQs.")
                 : String(localized: "They get a profile of their own: own EQs and Personal Tuning, also to edit when they are not connected."))
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { name = model.suggestedName(for: new) }
        .onChange(of: new) {
            name = model.suggestedName(for: new)
            askedNo = false
        }
        .animation(.smooth, value: askedNo)
    }
}

/// No earbuds added yet and none connected: what to do, instead of controls that cannot work.
struct NoEarbudsCard: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "earbuds")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(AppColor.accent)
                .symbolEffect(.pulse)
                .frame(width: 64, height: 64)
                .appGlass(.regular, in: .circle)
            Text("Connect your earbuds")
                .font(.app(.headline, weight: .demiBold))
            Text("Take them out of the case and connect them in the Bluetooth settings. FlyEQ recognises them by itself.")
                .font(.app(.subheadline))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            #if os(macOS)
            Button("Open Bluetooth Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
            }
            .glassButton()
            #endif
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}

/// Settings of earbuds that are not the connected ones: they can only be read from the earbuds themselves.
struct OtherProfileNote: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.newEarbuds != nil {
            ProfileBanner().padding(.vertical, 4)  // the connected earbuds have no profile yet: add them here
        } else {
            note
        }
    }

    private var note: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("The settings of \(model.deviceName) show when they are connected. Their EQs can be edited now.")
                .font(.app(.subheadline))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let other = model.connectedProfile {
                Button("Switch to \(other.name)") { model.switchProfile(other.id) }
                    .glassButton()
            }
        }
        .padding(.vertical, 4)
    }
}
