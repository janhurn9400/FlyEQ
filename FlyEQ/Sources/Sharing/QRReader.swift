import CoreImage
import Foundation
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

    /// The first FlyEQ link anywhere in a pasted text (a Reddit post or a chat message around it is fine).
    static func link(inText text: String?) -> URL? {
        guard let text, let range = text.range(of: #"flyeq://[^\s<>"')\]]+"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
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

    static let noPastedLink = String(localized: "In der Zwischenablage ist kein FlyEQ-Link. Kopiere zuerst einen Link, der mit flyeq:// beginnt.")

    static func link(in payload: String?) -> URL? {
        guard let payload, let url = URL(string: payload.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "flyeq" else { return nil }
        return url
    }
}
