import CoreImage
import Foundation
import RaceKit
import SwiftUI
import Vision
#if os(iOS)
import UIKit
#else
import AppKit
#endif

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

    /// The first FlyEQ link, else an AirReps Studio sound link, anywhere in a pasted text (a Reddit post or a chat message
    /// around it is fine).
    static func link(inText text: String?) -> URL? {
        guard let text else { return nil }
        guard let range = text.range(of: #"flyeq://[^\s<>"')\]]+"#, options: [.regularExpression, .caseInsensitive]) else {
            return EQTextImport.studioLink(in: text)
        }
        return link(in: String(text[range]))
    }

    /// The FlyEQ link on the clipboard, if there is one. On the iPhone reading it may show the system's paste prompt.
    @MainActor static func pastedLink() -> URL? {
        #if os(iOS)
        link(inText: UIPasteboard.general.string)
        #else
        link(inText: NSPasteboard.general.string(forType: .string))
        #endif
    }

    static let notALink = String(localized: "That is not a FlyEQ link. A link starts with flyeq://.")

    static func link(in payload: String?) -> URL? {
        guard let payload, let url = URL(string: payload.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "flyeq" else { return nil }
        return url
    }
}

/// "Paste link" when the clipboard holds no FlyEQ link: an alert with a field to paste or type the link into.
private struct LinkEntryAlert: ViewModifier {
    @Binding var isPresented: Bool
    let open: (URL) -> Void
    let invalid: () -> Void
    @State private var text = ""

    func body(content: Content) -> some View {
        content.alert("Paste link", isPresented: $isPresented) {
            TextField("flyeq://preset?d=…", text: $text)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                #endif
            Button("Cancel", role: .cancel) { text = "" }
            Button("Open") {
                let url = QRReader.link(inText: text)
                text = ""
                if let url { open(url) } else { invalid() }
            }
        } message: {
            Text("There is no FlyEQ link on the clipboard. Paste it here.")
        }
    }
}

extension View {
    func linkEntryAlert(isPresented: Binding<Bool>, open: @escaping (URL) -> Void, invalid: @escaping () -> Void) -> some View {
        modifier(LinkEntryAlert(isPresented: isPresented, open: open, invalid: invalid))
    }
}
