#if os(iOS)
import CoreImage
import PhotosUI
import SwiftUI
import Vision
import VisionKit

/// "Import preset" on the iPhone: from Files, by scanning a QR code with the camera, or from a picture in Photos
/// (a screenshot of a Reddit post, say). Every route ends in `AppModel.open`, which only parses and validates:
/// the import preview still asks before anything is stored or sent.
struct PresetImportMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var route: PresetImportRoute?

    @State private var photo: PhotosPickerItem?
    /// Link found by the scanner, opened once its sheet is gone (two sheets can't swap in one step).
    @State private var scanned: URL?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: isRoute(.files), allowedContentTypes: [.flyeqPreset, .flyeqLibrary, .json, .plainText]) { result in
                if case .success(let url) = result { model.open(url) }
            }
            .photosPicker(isPresented: isRoute(.photos), selection: $photo, matching: .images)
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil
                Task { await readQR(from: item) }
            }
            .linkEntryAlert(isPresented: isRoute(.link), open: { model.open($0) },
                            invalid: { model.errorMessage = QRReader.notALink })
            .sheet(isPresented: isRoute(.camera), onDismiss: {
                if let url = scanned { scanned = nil; model.open(url) }
            }) {
                QRScannerSheet { url in
                    scanned = url
                    route = nil
                }
            }
    }

    private func isRoute(_ r: PresetImportRoute) -> Binding<Bool> {
        Binding(get: { route == r }, set: { if !$0, route == r { route = nil } })
    }

    private func readQR(from item: PhotosPickerItem) async {
        // A photo that cannot be loaded (still in iCloud, no network) holds no code either: say so, don't stay silent.
        let data = try? await item.loadTransferable(type: Data.self)
        let links = await Task.detached { data.map(QRReader.links(in:)) ?? [] }.value
        if let url = links.first {
            // Let the photo picker finish leaving first: a sheet presented during its exit can be laid out
            // without the safe area (the header then slides under the Duo's camera).
            try? await Task.sleep(for: .milliseconds(500))
            model.open(url)
        } else {
            model.errorMessage = String(localized: "No FlyEQ QR code was found in the image.")
        }
    }
}

enum PresetImportRoute: Hashable {
    case files, camera, photos, link

    /// Live scanning needs a camera with the Neural Engine; the simulator and old devices have none.
    @MainActor static var cameraSupported: Bool { DataScannerViewController.isSupported }
}

/// The menu entries, for the "Import preset" row.
struct PresetImportItems: View {
    @Environment(AppModel.self) private var model
    @Binding var route: PresetImportRoute?

    var body: some View {
        Button("Paste link", systemImage: "doc.on.clipboard") {
            if let url = QRReader.pastedLink() { model.open(url) } else { route = .link }
        }
        Button("Paste EQ Text", systemImage: "text.badge.plus") { model.pasteEQText() }
        Button("From Files", systemImage: "folder") { route = .files }
        if PresetImportRoute.cameraSupported {
            Button("Scan QR Code", systemImage: "qrcode.viewfinder") { route = .camera }
        }
        Button("From Photos", systemImage: "photo.on.rectangle") { route = .photos }
    }
}

/// Full-screen camera that looks for a FlyEQ QR code and hands over the first one it sees.
struct QRScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    var hint: LocalizedStringKey = "Point the camera at the QR code of a FlyEQ preset."
    let found: (URL) -> Void

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                if DataScannerViewController.isAvailable {
                    QRScannerView(found: found)
                        .ignoresSafeArea()
                    Text(hint)
                        .font(.app(.callout, weight: .demiBold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .appGlass()
                        .padding(24)
                } else {
                    ContentUnavailableView("No Camera Access", systemImage: "camera",
                        description: Text("Allow FlyEQ to access the camera in Settings."))
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }
}

private struct QRScannerView: UIViewControllerRepresentable {
    let found: (URL) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.found = found
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var found: (URL) -> Void
        private var done = false

        init(found: @escaping (URL) -> Void) { self.found = found }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for case .barcode(let code) in items {
                if let url = QRReader.link(in: code.payloadStringValue) {
                    done = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    found(url)
                    return
                }
            }
        }
    }
}
#endif
