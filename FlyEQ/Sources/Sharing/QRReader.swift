import CoreImage
import Foundation
import Vision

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
