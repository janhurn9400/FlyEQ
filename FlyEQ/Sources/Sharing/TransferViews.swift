import CoreTransferable
import RaceKit
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

extension UTType {
    /// `.flyeqlib`, declared in Info.plist (UTExportedTypeDeclarations).
    static let flyeqLibrary = UTType(exportedAs: PresetLibrary.typeIdentifier, conformingTo: .json)
}

/// All EQs as a `.flyeqlib` file for the share sheet.
struct LibraryFile: Transferable {
    let library: PresetLibrary

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .flyeqLibrary) { try $0.library.fileData() }
            .suggestedFileName { _ in "FlyEQ-EQs.\(PresetLibrary.fileExtension)" }
    }
}

// MARK: - Settings section

/// Settings › "Transfer to another device": send all own EQs (QR code or file), or receive them.
struct TransferSection: View {
    @Environment(AppModel.self) private var model
    @State private var sending = false
    #if os(iOS)
    @State private var picking = false
    @State private var scanning = false
    @State private var enteringLink = false
    #endif

    var body: some View {
        Section {
            Button("Send EQs …", systemImage: "arrow.up.forward.square") { sending = true }
                .disabled(model.customEQs.isEmpty)
            #if os(iOS)
            Menu {
                Button("Scan QR Code", systemImage: "qrcode.viewfinder") { scanning = true }
                Button("Paste link", systemImage: "doc.on.clipboard") {
                    if let url = QRReader.pastedLink() { model.open(url, transfer: true) } else { enteringLink = true }
                }
                Button("From Files", systemImage: "folder") { picking = true }
            } label: {
                Label("Receive EQs …", systemImage: "arrow.down.forward.square")
            }
            #else
            Button("Receive EQs …", systemImage: "arrow.down.forward.square") {
                MenuBarController.shared?.receiveTransfer()
            }
            #endif
        } header: {
            Text("Transfer to Another Device")
        } footer: {
            Text("Transfers all your custom EQs, e.g. from the Mac to the iPhone. The other device recognises EQs already on the earbuds; nothing is written again.")
        }
        .sheet(isPresented: $sending) {
            TransferSendView()
                .environment(model)
                #if os(iOS)
                .presentationDragIndicator(.visible)
                #endif
        }
        #if os(iOS)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.flyeqLibrary, .json]) { result in
            if case .success(let url) = result { model.open(url, transfer: true) }
        }
        .linkEntryAlert(isPresented: $enteringLink, open: { model.open($0, transfer: true) },
                        invalid: { model.errorMessage = QRReader.notALink })
        .fullScreenCover(isPresented: $scanning) {
            QRScannerSheet(hint: "Point the camera at the transfer code on the other device.") { url in
                scanning = false
                model.open(url, transfer: true)
            }
        }
        #endif
    }
}

/// The QR code with all own EQs (when it is small enough to scan), and the file.
struct TransferSendView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let library = model.libraryForTransfer
        VStack(spacing: 16) {
            Text("Transfer to Another Device")
                .font(.app(.title3, weight: .bold))
            if let library {
                Text("\(library.presets.count) EQs")
                    .font(.app(.callout))
                    .foregroundStyle(.secondary)
                if let link = library.qrLink() {
                    QRCodeView(text: link.absoluteString, logo: false, correction: "M")
                        .frame(width: 260, height: 260)
                        .padding(14)
                        .background(.white, in: .rect(cornerRadius: 18))
                    Text(scanHint)
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Label("Too many EQs for a QR code. Share the file, e.g. with AirDrop or via iCloud Drive.",
                          systemImage: "doc")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                fileButton(library)
            }
            Button("Done") { dismiss() }
                .glassButton()
                .keyboardShortcut(.defaultAction)
        }
        .padding(24)
        #if os(macOS)
        .frame(width: 380)
        #endif
    }

    private var scanHint: String {
        #if os(iOS)
        String(localized: "On the Mac: FlyEQ Settings › App › Receive EQs, then hold the code up to the camera.")
        #else
        String(localized: "On the iPhone: FlyEQ › Settings › Transfer to Another Device › Receive EQs › Scan QR Code.")
        #endif
    }

    @ViewBuilder private func fileButton(_ library: PresetLibrary) -> some View {
        #if os(iOS)
        ShareLink(item: LibraryFile(library: library), preview: SharePreview("FlyEQ EQs")) {
            Label("Share as File", systemImage: "square.and.arrow.up")
        }
        .glassButton()
        #else
        Button("Save as File …", systemImage: "square.and.arrow.down") {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "FlyEQ-EQs.\(PresetLibrary.fileExtension)"
            panel.allowedContentTypes = [.flyeqLibrary]
            if panel.runModal() == .OK, let url = panel.url, let data = try? library.fileData() {
                try? data.write(to: url)
            }
        }
        .glassButton()
        #endif
    }
}

// MARK: - Confirmation

extension IncomingLibrary {
    var title: String {
        warn ? String(localized: "This Is a Whole EQ Collection") : String(localized: "Add \(count) EQs?")
    }

    var message: String {
        let names = library.presets.prefix(6).map(\.name).joined(separator: ", ") + (count > 6 ? " …" : "")
        var text = warn
            ? String(localized: "Not a single preset but \(count) EQs from another device: \(names). Only add them if they are your own.")
            : String(localized: "\(names).")
        if existing > 0 { text += "\n" + String(localized: "\(existing) of them are already in the app and will be skipped.") }
        if tuning != nil {
            text += "\n" + (warn
                ? String(localized: "It also holds a Personal Tuning (a hearing test result). Take it only if it is yours.")
                : replacesTuning
                ? String(localized: "It also brings the Personal Tuning from the other device. Take it to sound the same on both, or keep the one from this device.")
                : String(localized: "Your Personal Tuning from the other device comes along, so both sound the same."))
        }
        text += "\n" + String(localized: "Nothing is written to the earbuds.")
        return text
    }

    /// New EQs to add.
    var new: Int { count - existing }

    /// Anything to take at all: new EQs, or a Personal Tuning.
    var canAdd: Bool { new > 0 || tuning != nil }

    /// The main button: EQs (with the tuning when it does not replace one here), or the tuning alone.
    var confirmTitle: String {
        if new == 0 { return String(localized: "Take Personal Tuning") }
        return new == 1 ? String(localized: "Add 1 EQ") : String(localized: "Add \(new) EQs")
    }

    /// The tuning needs its own button: it would replace this device's, or the collection did not come as a transfer.
    private var tuningOnRequest: Bool { replacesTuning || warn }

    /// Tuning that the main button takes along.
    var confirmTuning: PresetLibrary.Tuning? { tuningOnRequest && new > 0 ? nil : tuning }

    /// Second button when the tuning is only taken on request: EQs and the other tuning.
    var alsoTuningTitle: String? {
        guard tuning != nil, tuningOnRequest, new > 0 else { return nil }
        return String(localized: "Add and Take Personal Tuning")
    }
}

#if os(iOS)
/// iPhone: asks before a received collection is added. (The Mac asks with an alert from `MenuBarController`.)
struct LibraryConfirmation: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.alert(
            model.incomingLibrary?.title ?? "",
            isPresented: Binding(get: { model.incomingLibrary != nil }, set: { if !$0 { model.incomingLibrary = nil } }),
            presenting: model.incomingLibrary
        ) { incoming in
            Button("Cancel", role: .cancel) {}
            if incoming.canAdd {
                Button(incoming.confirmTitle) { model.importLibrary(incoming.library, tuning: incoming.confirmTuning) }
            }
            if let title = incoming.alsoTuningTitle {
                Button(title) { model.importLibrary(incoming.library, tuning: incoming.tuning) }
            }
        } message: { incoming in
            Text(incoming.message)
        }
    }
}
#endif

// MARK: - Undo

/// Glass button that offers to undo the last destructive action, with the time left as a ring.
struct UndoToast: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let offer = model.undoOffer {
            HStack(spacing: 10) {
                TimelineView(.periodic(from: .now, by: 0.25)) { context in
                    let left = max(0, offer.until.timeIntervalSince(context.date))
                    ZStack {
                        Circle().stroke(.secondary.opacity(0.3), lineWidth: 2.5)
                        Circle()
                            .trim(from: 0, to: left / AppModel.undoSeconds)
                            .stroke(.tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 0.25), value: left)
                        Text("\(Int(left.rounded(.up)))")
                            .font(.system(size: 9, weight: .semibold).monospacedDigit())
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.smooth, value: Int(left.rounded(.up)))
                    }
                    .frame(width: 22, height: 22)
                }
                Text(offer.title)
                    .font(.app(.callout, weight: .medium))
                    .lineLimit(1)
                Button("Undo", systemImage: "arrow.uturn.backward") { withAnimation(.smooth) { model.performUndo() } }
                    .font(.app(.callout, weight: .demiBold))
                    .buttonStyle(.borderless)
                Button("Close", systemImage: "xmark") { withAnimation(.smooth) { model.dismissUndo() } }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .appGlass(.regular.interactive(), in: .capsule)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(offer.id)
        }
    }
}
