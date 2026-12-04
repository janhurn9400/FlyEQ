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
            .fileImporter(isPresented: isRoute(.files), allowedContentTypes: [.flyeqPreset, .json]) { result in
                if case .success(let url) = result { model.open(url) }
            }
            .photosPicker(isPresented: isRoute(.photos), selection: $photo, matching: .images)
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil
                Task { await readQR(from: item) }
            }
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
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        let links = await Task.detached { QRReader.links(in: data) }.value
        if let url = links.first {
            // Let the photo picker finish leaving first: a sheet presented during its exit can be laid out
            // without the safe area (the header then slides under the Duo's camera).
            try? await Task.sleep(for: .milliseconds(500))
            model.open(url)
        } else {
            model.errorMessage = String(localized: "Im Bild wurde kein FlyEQ-QR-Code gefunden.")
        }
    }
}

enum PresetImportRoute: Hashable {
    case files, camera, photos

    /// Live scanning needs a camera with the Neural Engine; the simulator and old devices have none.
    @MainActor static var cameraSupported: Bool { DataScannerViewController.isSupported }
}

/// The menu entries, for the "Import preset" row.
struct PresetImportItems: View {
    @Binding var route: PresetImportRoute?

    var body: some View {
        Button("Aus Dateien", systemImage: "folder") { route = .files }
        if PresetImportRoute.cameraSupported {
            Button("QR-Code scannen", systemImage: "qrcode.viewfinder") { route = .camera }
        }
        Button("Aus Fotos", systemImage: "photo.on.rectangle") { route = .photos }
    }
}

// MARK: - QR codes

enum QRReader {
    /// FlyEQ links in the QR codes of a picture. Other codes are ignored: only `flyeq://` reaches the import.
    static func links(in imageData: Data) -> [URL] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(data: imageData, options: [:])
        if (try? handler.perform([request])) != nil {
            let links = (request.results ?? []).compactMap { link(in: $0.payloadStringValue) }
            if !links.isEmpty { return links }
        }
        // Fallback: Core Image's detector runs without the Neural Engine (simulator, where Vision can fail).
        guard let image = CIImage(data: imageData),
              let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                        options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]) else { return [] }
        return detector.features(in: image).compactMap { link(in: ($0 as? CIQRCodeFeature)?.messageString) }
    }

    static func link(in payload: String?) -> URL? {
        guard let payload, let url = URL(string: payload.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "flyeq" else { return nil }
        return url
    }
}

/// Full-screen camera that looks for a FlyEQ QR code and hands over the first one it sees.
private struct QRScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let found: (URL) -> Void

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                if DataScannerViewController.isAvailable {
                    QRScannerView(found: found)
                        .ignoresSafeArea()
                    Text("Halte die Kamera auf den QR-Code eines FlyEQ-Presets.")
                        .font(.app(.callout, weight: .demiBold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .glassEffect()
                        .padding(24)
                } else {
                    ContentUnavailableView("Kein Kamerazugriff", systemImage: "camera",
                        description: Text("Erlaube FlyEQ in den Einstellungen den Zugriff auf die Kamera."))
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", systemImage: "xmark") { dismiss() }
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
