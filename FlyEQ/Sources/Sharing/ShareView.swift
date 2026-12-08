import RaceKit
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Share content: name, curve and QR code in the middle, colour choice below, share buttons at the bottom.
/// It sits on Liquid Glass with the colour blobs behind it (Mac: `ShareBubble` in the menu panel, iPhone: sheet background).
struct ShareView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    let id: UUID
    @AppStorage("shareAuthor") private var author = ""
    @State private var copied = false
    /// Bumped when the model question is answered, so the preset picks up the model at once.
    @State private var modelAnswers = 0
    #if os(iOS)
    /// The poster, rendered ahead (when the panel opens and after each change): the share sheet then gets a real
    /// picture, which shows as its preview and offers "Save Image" (Photos).
    @State private var poster: UIImage?
    #endif

    var body: some View {
        if let eq = model.customEQ(id) {
            let _ = modelAnswers
            let preset = eq.shared(author: author, origin: model.presetOrigin(base: eq.base))
            let valid = try? preset.validated()
            let link = valid.flatMap { try? $0.link().absoluteString }
            let theme = PresetTheme.at(eq.effectiveTheme)
            content(eq: eq, preset: valid ?? preset, link: link, theme: theme)
                .animation(.smooth, value: eq.effectiveTheme)
                // Plain cards are light or dark whatever the device uses, so the preview matches the image.
                .environment(\.colorScheme, theme.plain ?? scheme)
        } else {
            ContentUnavailableView("EQ not found", systemImage: "slider.horizontal.3")
        }
    }

    @ViewBuilder
    private func content(eq: CustomEQ, preset: SharedPreset, link: String?, theme: PresetTheme) -> some View {
        let stack = VStack(spacing: 16) {
            panel(eq: eq, preset: preset, link: link, theme: theme)
            themePicker(eq)
            ModelQuestion { modelAnswers += 1 }
            shareButtons(preset: preset, link: link)
            GallerySubmitButton(preset: preset)
        }
        #if os(macOS)
        stack
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        #else
        ScrollView {
            // Room below the sheet's grabber, and from the rounded corners at the sides.
            stack
                .padding(.horizontal, 24)
                .padding(.top, 30)
                .padding(.bottom, 24)
                .fittedSheet()
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    /// The glass panel: what ends up on the image, with name and author editable in place.
    private func panel(eq: CustomEQ, preset: SharedPreset, link: String?, theme: PresetTheme) -> some View {
        VStack(spacing: 12) {
            PosterHeader(preset: preset)
            TextField("Name", text: Binding(
                get: { eq.name },
                set: { model.renameCustom(id, to: String($0.prefix(SharedPreset.maxNameLength))) }))
                .font(.custom("AvenirNext-Bold", size: 26))
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                .foregroundStyle(.primary)
            HStack(spacing: 6) {
                Text("Base: \(preset.posterBaseTitle) ·")
                TextField("Author (optional)", text: Binding(
                    get: { author },
                    set: { author = String($0.prefix(SharedPreset.maxNameLength)) }))
                    .textFieldStyle(.plain)
                    .fixedSize()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
            }
            .font(.custom("AvenirNext-Medium", size: 13))
            .foregroundStyle(.secondary)

            PosterCurve(bands: preset.displayBands, theme: theme)
                .frame(height: 54)
                .padding(.vertical, 2)

            if let link {
                QRPlate(link: link, theme: theme)
                    .frame(width: 210, height: 210)
                    .contentTransition(.opacity)
            } else {
                Text("Give the EQ a name to share it.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                    .frame(height: 210)
            }
        }
        // White on dark glass, dark on light glass, like the exported image in the same mode.
        .foregroundStyle(.primary)
        .shadow(color: .black.opacity(scheme == .dark ? 0.18 : 0), radius: 6, y: 1)
    }

    private func themePicker(_ eq: CustomEQ) -> some View {
        HStack(spacing: 6) {
            ForEach([SharedPreset.plainLightTheme, SharedPreset.plainDarkTheme], id: \.self) { i in
                plainButton(eq, i)
            }
            Divider().frame(height: 18).padding(.horizontal, 2)
            ForEach(PresetTheme.all.indices, id: \.self) { i in
                let t = PresetTheme.at(i)
                let selected = i == eq.effectiveTheme
                Button {
                    model.setTheme(id, i)
                } label: {
                    Circle()
                        .fill(AngularGradient(colors: [t.colors[0], t.colors[2], t.colors[4], t.colors[8], t.colors[0]], center: .center))
                        .frame(width: 20, height: 20)
                        .padding(3)
                        .overlay(Circle().strokeBorder(.primary.opacity(0.8), lineWidth: selected ? 2 : 0))
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
                #if os(macOS)
                .help(t.name)
                #endif
            }
        }
        .sensoryFeedback(.selection, trigger: eq.effectiveTheme)
    }

    /// A plain card without aura: the light or dark background with a sun or moon.
    private func plainButton(_ eq: CustomEQ, _ i: Int) -> some View {
        let t = PresetTheme.at(i)
        let selected = i == eq.effectiveTheme
        let plain = t.plain ?? .light
        return Button {
            model.setTheme(id, i)
        } label: {
            Circle()
                .fill(AuraBlobs.base(plain))
                .overlay(Circle().strokeBorder(.gray.opacity(0.5), lineWidth: 0.5))
                .overlay {
                    Image(systemName: plain == .dark ? "moon.fill" : "sun.max.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(plain == .dark ? .white : .black.opacity(0.7))
                }
                .frame(width: 20, height: 20)
                .padding(3)
                .overlay(Circle().strokeBorder(.primary.opacity(0.8), lineWidth: selected ? 2 : 0))
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        #if os(macOS)
        .help(t.name)
        #endif
    }

    private func shareButtons(preset: SharedPreset, link: String?) -> some View {
        // The image looks like the popup: dark or light with the colour aura.
        let image = PresetImageSource(preset: preset, link: link, scheme: scheme)
        return GlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                #if os(macOS)
                ShareLink(item: image, preview: SharePreview(preset.name, image: Image(systemName: "qrcode"))) {
                    Label("Share image", systemImage: "square.and.arrow.up")
                        .oneLine()
                        .frame(maxWidth: .infinity)
                }
                .prominentButton()
                #else
                Group {
                    if let poster {
                        let picture = Image(uiImage: poster)
                        ShareLink(item: picture, preview: SharePreview(preset.name, image: picture)) { imageLabel }
                    } else {
                        Button {} label: { imageLabel }.disabled(true)
                    }
                }
                .prominentButton()
                .task(id: "\(preset)|\(link ?? "")") {
                    poster = image.render().flatMap(UIImage.init(data:))
                }
                #endif

                #if os(macOS)
                Menu {
                    Button("Save image …", systemImage: "photo") { saveImage(image) }
                    Button("Save file (.flyeq) …", systemImage: "doc") { saveFile(preset) }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.down")
                        .oneLine()
                        .frame(maxWidth: .infinity)
                }
                .menuIndicator(.hidden)
                .glassButton()
                #else
                ShareLink(item: PresetFile(preset: preset), preview: SharePreview("\(preset.fileBaseName).flyeq")) {
                    Label("File", systemImage: "doc")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(.primary)
                }
                .glassButton()
                #endif

                Button {
                    guard let link else { return }
                    copyToPasteboard(link)
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                } label: {
                    Image(systemName: copied ? "checkmark" : "link")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 20)
                        #if os(iOS)
                        .foregroundStyle(.primary)
                        #endif
                }
                .glassButton()
                .accessibilityLabel("Copy link")
                #if os(macOS)
                .help("Copy link")
                #endif
            }
            .controlSize(.large)
            .font(.app(.body, weight: .demiBold))
            .disabled(link == nil)
        }
    }

    private func copyToPasteboard(_ s: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
        #else
        UIPasteboard.general.string = s
        #endif
    }

    #if os(iOS)
    // Short, one line: the same height and width as the file button beside it.
    private var imageLabel: some View {
        Label("Image", systemImage: "square.and.arrow.up")
            .lineLimit(1)
            .frame(maxWidth: .infinity)
    }
    #endif

    #if os(macOS)
    private func saveImage(_ image: PresetImageSource) {
        guard let data = image.render() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(image.preset.fileBaseName).png"
        let done: (NSApplication.ModalResponse) -> Void = { response in
            if response == .OK, let url = panel.url { try? data.write(to: url) }
        }
        // As a sheet on the popup, so it stays open meanwhile.
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: done) } else { panel.begin(completionHandler: done) }
    }

    private func saveFile(_ preset: SharedPreset) {
        guard let data = try? preset.fileData() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.flyeqPreset]
        panel.nameFieldStringValue = "\(preset.fileBaseName).flyeq"
        let done: (NSApplication.ModalResponse) -> Void = { response in
            if response == .OK, let url = panel.url { try? data.write(to: url) }
        }
        // As a sheet on the popup, so it stays open meanwhile.
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: done) } else { panel.begin(completionHandler: done) }
    }
    #endif
}

/// The poster as an image for the share sheet, rendered when it is shared: the blobs as they are at that moment,
/// in the current light or dark look.
struct PresetImageSource: Transferable {
    let preset: SharedPreset
    let link: String?
    let scheme: ColorScheme

    @MainActor
    func render() -> Data? {
        PresetPoster.png(preset: preset, link: link, phase: Date().timeIntervalSinceReferenceDate, scheme: scheme)
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { source in
            guard let data = await MainActor.run(body: { source.render() }) else { throw CocoaError(.fileWriteUnknown) }
            return data
        }
        .suggestedFileName { "\($0.preset.fileBaseName).png" }
    }
}


#if os(iOS)
extension View {
    /// On a sheet's content: the sheet opens as tall as this view, not half empty; it can still be pulled to
    /// full height (and scrolls there if the content outgrows the screen).
    func fittedSheet() -> some View { modifier(FittedSheet()) }
}

private struct FittedSheet: ViewModifier {
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .presentationDetents(height > 0 ? [.height(height), .large] : [.large])
    }
}
#endif
