import RaceKit
import SwiftUI

/// Loads the preset gallery from GitHub and keeps the last copy for offline use (Caches). Plain HTTPS GET, no
/// account, nothing sent but the request itself.
@MainActor
@Observable
final class GalleryLoader {
    enum State: Equatable {
        case loading
        case loaded(PresetGallery)
        case failed
    }

    private(set) var state: State = .loading
    /// Shown from the cache because the download failed.
    private(set) var offline = false

    private static var cacheURL: URL { URL.cachesDirectory.appending(path: "gallery-index.json") }

    init() {
        if let data = try? Data(contentsOf: Self.cacheURL), let g = try? PresetGallery(data: data) { state = .loaded(g) }
    }

    func load() async {
        #if DEBUG
        // `-galleryFile <path>`: a local index instead of the download, to try entries before they are published.
        if let path = UserDefaults.standard.string(forKey: "galleryFile"),
           let g = try? PresetGallery(data: Data(contentsOf: URL(filePath: path))) {
            state = .loaded(g)
            return
        }
        #endif
        if case .failed = state { state = .loading }
        do {
            var request = URLRequest(url: PresetGallery.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.setValue("FlyEQ", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let gallery = try PresetGallery(data: data)
            state = .loaded(gallery)
            offline = false
            try? data.write(to: Self.cacheURL, options: .atomic)
        } catch {
            if case .loaded = state { offline = true } else { state = .failed }
        }
    }
}

/// Community EQs to browse, listen to and add (Equalizer › Preset Gallery). A tap opens the usual import preview,
/// which asks before anything is stored; nothing reaches the earbuds until the EQ is chosen.
struct GalleryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var loader = GalleryLoader()
    @State private var query = ""
    /// Newest first, or closest to the user's own sound first.
    @AppStorage("gallery.bestMatch") private var bestMatch = false
    /// Every EQ, or only those made on the user's model or on the same factory tuning.
    @AppStorage("gallery.mine") private var mineOnly = false
    /// Bumped when the model question is answered, so the filter uses the model at once.
    @State private var modelAnswers = 0
    /// Mac: the gallery is its own window; a chosen preset opens in the menu bubble.
    var onChoose: ((SharedPreset) -> Void)?

    var body: some View {
        content
            .navigationTitle("Preset Gallery")
            .searchable(text: $query, prompt: Text("Name, author or description"))
            .toolbar {
                ToolbarItem {
                    Menu {
                        Picker("Show", selection: $mineOnly.animation(.smooth)) {
                            Label("All Earbuds", systemImage: "square.grid.2x2").tag(false)
                            Label("My Earbuds", systemImage: "earbuds").tag(true)
                        }
                    } label: {
                        Label("Filter", systemImage: mineOnly ? "line.3.horizontal.decrease.circle.fill"
                                                              : "line.3.horizontal.decrease.circle")
                    }
                }
            }
            .task { await loader.load() }
            .refreshable { await loader.load() }
    }

    @ViewBuilder private var content: some View {
        switch loader.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            ContentUnavailableView {
                Label("Gallery not available", systemImage: "wifi.exclamationmark")
            } description: {
                Text("FlyEQ could not load the gallery. Check the internet connection and try again.")
            } actions: {
                Button("Try Again") { Task { await loader.load() } }
            }
        case .loaded(let gallery):
            list(gallery)
        }
    }

    /// The user's own sound: the newest EQ that "Find My Sound" made (as it is now, adjustments included).
    private var mySound: SoundMatch.Sound? {
        model.customEQs.filter { $0.found != nil }.max { $0.found!.date < $1.found!.date }
            .map { SoundMatch.Sound(bands: $0.bands, base: $0.base) }
    }

    /// How far each entry is from the user's sound (dB); empty without a sound. Entries whose factory tuning is not
    /// known yet have none.
    private func distances(_ gallery: PresetGallery) -> [String: Double] {
        guard let mine = mySound else { return [:] }
        var out: [String: Double] = [:]
        for entry in gallery.entries {
            let eq = CustomEQ(entry.preset)
            out[entry.id] = SoundMatch.distance(mine, SoundMatch.Sound(bands: eq.bands, base: eq.base), stock: model.stockCurves)
        }
        return out
    }

    private func list(_ gallery: PresetGallery) -> some View {
        let distances = distances(gallery)
        let _ = modelAnswers
        let myModel = model.myModel
        let found = PresetGallery(entries: gallery.search(query).filter {
            !mineOnly || $0.preset.isMade(forModel: myModel, stock: model.stockCurves)
        })
        let entries = bestMatch ? found.ranked(by: distances) : found.entries
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Order", selection: $bestMatch.animation(.smooth)) {
                    Text("Newest").tag(false)
                    Text("Best Match").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if !model.canAddEQ {
                    EQLimitNote()
                }
                if bestMatch && mySound == nil {
                    findMySoundHint
                }
                if mineOnly {
                    ModelQuestion { modelAnswers += 1 }
                    mineHint(myModel)
                }
                if loader.offline {
                    Label("Offline: the last loaded gallery", systemImage: "wifi.slash")
                        .font(.app(.footnote, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                if entries.isEmpty {
                    Text(mineOnly && query.isEmpty ? "No EQs made on your earbuds yet." : "No EQ matches your search.")
                        .foregroundStyle(.secondary).padding(.vertical, 30)
                        .frame(maxWidth: .infinity)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                    ForEach(entries) { entry in
                        Button { choose(entry.preset) } label: {
                            GalleryTile(entry: entry, matches: distances[entry.id].map { $0 <= SoundMatch.close } ?? false,
                                        mine: entry.preset.isMade(forModel: myModel, stock: model.stockCurves))
                        }
                        .buttonStyle(TileButtonStyle())
                        .disabled(!model.canAddEQ)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("EQs shared by FlyEQ users. A curve builds on its base tuning, so it may sound a little different on other earbuds. Every preset contains only EQ values and is checked before use.")
                    Text("Share your own: open one of your EQs › Share › Submit to Gallery.")
                }
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            }
            .padding(16)
            .animation(.smooth, value: entries.map(\.id))
        }
        #if os(iOS)
        .auraPage()
        #endif
    }

    /// "My Earbuds": what the filter goes by, and how to widen it. Same chip is not enough: earbuds with one chip are
    /// often tuned differently, so it takes the same model or exactly the same factory tuning.
    private func mineHint(_ myModel: String?) -> some View {
        let text: String = if let name = CloneModels.model(id: myModel)?.name {
            String(localized: "EQs made on \(name) or on earbuds with the same factory tunings as yours.")
        } else if model.stockCurves.isEmpty {
            String(localized: "Connect your earbuds once so FlyEQ knows their factory tuning. Picking your model in Settings finds more.")
        } else {
            String(localized: "EQs made on earbuds with the same factory tunings as yours. Pick your model in Settings to also see EQs from the same model.")
        }
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: "earbuds")
                .font(.title3)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 8) {
                Text(text)
                    .font(.app(.footnote))
                    .fixedSize(horizontal: false, vertical: true)
                Button("Show All Earbuds") { withAnimation(.smooth) { mineOnly = false } }
                    .font(.app(.footnote, weight: .demiBold))
                    .buttonStyle(.borderless)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary.opacity(0.7), in: .rect(cornerRadius: 16, style: .continuous))
    }

    /// "Best Match" before there is a sound to match: what it needs, and the way there.
    private var findMySoundHint: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: FoundSound.symbol)
                .font(.title3)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 8) {
                Text("Find your sound first: a few A/B comparisons with your own music. Then the EQs closest to it come first and are marked.")
                    .font(.app(.footnote))
                    .fixedSize(horizontal: false, vertical: true)
                Button("Find My Sound") {
                    #if os(iOS)
                    model.soundFinderOpen = true
                    #else
                    MenuBarController.shared?.showSoundFinder()
                    #endif
                }
                .font(.app(.footnote, weight: .demiBold))
                .buttonStyle(.borderless)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary.opacity(0.7), in: .rect(cornerRadius: 16, style: .continuous))
    }

    private func choose(_ preset: SharedPreset) {
        if let onChoose { onChoose(preset) } else { model.incomingPreset = IncomingPreset(preset: preset) }
    }
}

/// A gallery tile: badge (community or FlyEQ), the curve, name, what it is for, and who shared it. Same light as
/// the simple EQ's blob: a soft cyan–violet–pink glow under clear glass, turned a little differently per tile.
private struct GalleryTile: View {
    let entry: PresetGallery.Entry
    /// Close to the user's own sound ("Find My Sound").
    var matches = false
    /// Made on the user's model or factory tuning.
    var mine = false
    @Environment(\.colorScheme) private var scheme

    private static let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                GalleryBadge(official: entry.official)
                Spacer(minLength: 4)
                if matches {
                    // In place of the base: the one thing that matters more on a matching tile.
                    Label("Fits You", systemImage: FoundSound.symbol)
                        .font(.app(.caption2, weight: .demiBold))
                        .foregroundStyle(.tint)
                        .lineLimit(1)
                        .accessibilityLabel(Text("Close to your sound"))
                } else {
                    Text(entry.preset.posterBaseTitle)
                        .font(.app(.caption2, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            PosterCurve(bands: entry.preset.displayBands, theme: PresetTheme.at(entry.preset.theme),
                        colors: [ToneBlob.glowColors[0], ToneBlob.glowColors[2], ToneBlob.glowColors[3]])
                .frame(height: 44)
            Text(entry.preset.name)
                .font(.app(.headline, weight: .demiBold))
                .lineLimit(1)
            Text(entry.description)
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .lineLimit(3, reservesSpace: true)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if let device = entry.preset.origin?.device {
                // Where it was made: on other earbuds the same curve keeps its character but sounds a little different.
                Label(device, systemImage: "earbuds")
                    .font(.app(.caption, weight: .medium))
                    .foregroundStyle(mine ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                    .accessibilityLabel(Text("Made on \(device)"))
            }
            Label("@\(entry.github)", systemImage: "person.crop.circle")
                .font(.app(.caption, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { glow.clipShape(Self.shape) }
        .appGlass(.clear, in: Self.shape)
        .contentShape(Self.shape)
        .accessibilityElement(children: .combine)
    }

    /// The blob's glow: an angular gradient in the blob's colours, blurred into a soft light behind the curve.
    private var glow: some View {
        GeometryReader { g in
            let turn = Double(entry.id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % 360)
            Ellipse()
                .fill(AngularGradient(colors: ToneBlob.glowColors, center: .center, angle: .degrees(turn)))
                .frame(width: g.size.width * 0.95, height: g.size.height * 0.6)
                .position(x: g.size.width * 0.5, y: g.size.height * 0.4)
                .blur(radius: 26)
                .opacity(scheme == .dark ? 0.42 : 0.5)
        }
        .background(AuraBlobs.base(scheme).opacity(scheme == .dark ? 0.55 : 0.7))
        .allowsHitTesting(false)
    }
}

/// "Community" for submitted presets, "FlyEQ" for the app's own starters.
private struct GalleryBadge: View {
    let official: Bool

    var body: some View {
        Label(official ? "FlyEQ" : String(localized: "Community"),
              systemImage: official ? "checkmark.seal.fill" : "person.2.fill")
            .font(.app(.caption2, weight: .demiBold))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(official ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.orange))
            .background((official ? Color.accentColor : Color.orange).opacity(0.15), in: .capsule)
    }
}

/// Presses in slightly, like a card.
private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

/// "Submit to Gallery" in the share panel: asks what the EQ is for, then opens a prefilled GitHub issue in the
/// browser. The user reads it there and creates it themself; the app sends nothing. Their GitHub name becomes the
/// author in the gallery.
struct GallerySubmitButton: View {
    @Environment(\.openURL) private var openURL
    let preset: SharedPreset
    @State private var asking = false
    @State private var description = ""

    var body: some View {
        Button { asking = true } label: {
            Label("Submit to Gallery", systemImage: "square.grid.2x2")
        }
        .buttonStyle(.borderless)
        .font(.app(.footnote, weight: .demiBold))
        .help(String(localized: "Opens a prefilled post on GitHub (needs a free account). Once reviewed, the EQ appears in every FlyEQ's gallery."))
        .alert("Submit to Gallery", isPresented: $asking) {
            TextField("e.g. punchy bass for hip-hop", text: $description)
            Button("Cancel", role: .cancel) {}
            Button("Continue on GitHub") {
                if let issue = try? IssueLink.gallerySubmission(preset, description: description) { openURL(issue.url) }
            }
            .disabled(PresetGallery.cleanDescription(description).isEmpty)
        } message: {
            Text("In a few words: what is this EQ for, or how is it tuned? GitHub opens with everything filled in; your GitHub name is shown as the author.")
        }
    }
}
