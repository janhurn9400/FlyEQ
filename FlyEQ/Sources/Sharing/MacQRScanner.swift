#if os(macOS)
import AVFoundation
import AppKit
import SwiftUI
import Vision

/// Mac: scans a FlyEQ QR code held up to the camera (a phone showing a shared card, say). Frames go through
/// Vision; only `flyeq://` links are handed on, and the import page still asks before anything is stored.
@MainActor @Observable
final class MacQRScanner {
    enum Status: Equatable { case starting, running, denied, noCamera }

    private(set) var status = Status.starting
    let session = AVCaptureSession()
    private let reader = FrameReader()
    var onFound: ((URL) -> Void)?

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configure()
        case .notDetermined:
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                if granted { configure() } else { status = .denied }
            }
        default:
            status = .denied
        }
    }

    func stop() {
        let session = session
        DispatchQueue.global(qos: .userInitiated).async { session.stopRunning() }
    }

    private func configure() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            status = .noCamera
            return
        }
        session.beginConfiguration()
        session.sessionPreset = .high
        if session.canAddInput(input) { session.addInput(input) }
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(reader, queue: reader.queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        reader.onLink = { [weak self] url in
            Task { @MainActor in
                guard let self, self.status == .running else { return }
                self.status = .starting
                self.stop()
                self.onFound?(url)
            }
        }
        status = .running
        let session = session
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
    }
}

/// Reads frames off the main thread, a few per second, and reports the first FlyEQ link it sees.
private final class FrameReader: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "FlyEQ.qr")
    var onLink: ((URL) -> Void)?
    private var last = Date.distantPast

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard Date().timeIntervalSince(last) > 0.2, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        last = Date()
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try? VNImageRequestHandler(cvPixelBuffer: buffer, options: [:]).perform([request])
        if let url = (request.results ?? []).lazy.compactMap({ QRReader.link(in: $0.payloadStringValue) }).first {
            onLink?(url)
        }
    }
}

/// The camera image, mirrored like a video call so holding up a phone feels natural.
private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// Page in the menu bubble: live camera with a viewfinder frame, and a way out to a file.
struct MacQRScanView: View {
    let onFound: (URL) -> Void
    let onFile: () -> Void
    @State private var scanner = MacQRScanner()
    /// No link on the clipboard: a field to paste or type it into appears below the buttons.
    @State private var entering = false
    @State private var text = ""
    @State private var invalid = false
    @FocusState private var fieldFocused: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                switch scanner.status {
                case .denied:
                    message("video.slash", String(localized: "FlyEQ darf die Kamera nicht verwenden.")) {
                        Button("Systemeinstellungen öffnen") {
                            openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                        }
                        .glassButton()
                    }
                case .noCamera:
                    message("video.slash", String(localized: "Keine Kamera gefunden.")) { EmptyView() }
                case .starting, .running:
                    CameraPreview(session: scanner.session)
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(.white.opacity(0.85), style: StrokeStyle(lineWidth: 3, dash: [26, 14]))
                        .frame(width: 170, height: 170)
                        .shadow(color: .black.opacity(0.35), radius: 6)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 250)
            .background(.black.opacity(0.35))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.15)))

            Label("Halte den QR-Code eines FlyEQ-Presets vor die Kamera, zum Beispiel auf deinem Handy.",
                  systemImage: "qrcode.viewfinder")
                .font(.app(.callout))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 10) {
                Button {
                    if let url = QRReader.pastedLink() { onFound(url) } else { entering = true; fieldFocused = true }
                } label: {
                    Label("Link einfügen", systemImage: "doc.on.clipboard").oneLine().frame(maxWidth: .infinity)
                }
                // Off while the field is shown, so ⌘V pastes into it.
                .keyboardShortcut(entering ? nil : KeyboardShortcut("v", modifiers: .command))
                .help(String(localized: "Einen kopierten flyeq://-Link öffnen (⌘V)"))
                Button(action: onFile) {
                    Label("Datei oder Bild …", systemImage: "folder").oneLine().frame(maxWidth: .infinity)
                }
            }
            .glassButton()
            .controlSize(.large)
            // Inline instead of an alert: the menu panel does not take the focus, a modal alert would get lost.
            if entering {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        TextField("flyeq://preset?d=…", text: $text)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                            .focused($fieldFocused)
                            .onSubmit(openTyped)
                            .onChange(of: text) { invalid = false }
                        Button("Öffnen", action: openTyped)
                            .buttonStyle(.glassProminent)
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Text(invalid ? QRReader.notALink : String(localized: "In der Zwischenablage ist kein FlyEQ-Link. Füge ihn hier ein."))
                        .font(.app(.footnote))
                        .foregroundStyle(invalid ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 18)
        .onAppear {
            scanner.onFound = onFound
            scanner.start()
        }
        .onDisappear { scanner.stop() }
    }

    private func openTyped() {
        if let url = QRReader.link(inText: text) { onFound(url) } else { invalid = true }
    }

    private func message(_ symbol: String, _ text: String, @ViewBuilder action: () -> some View) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 30, weight: .semibold)).foregroundStyle(.secondary)
            Text(text).font(.app(.callout)).multilineTextAlignment(.center)
            action()
        }
        .padding()
    }
}
#endif
