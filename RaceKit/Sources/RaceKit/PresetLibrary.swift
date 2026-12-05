import Foundation

/// All of a user's own EQs, for moving them to another device ("Transfer to another device").
/// Built from `SharedPreset`s only: EQ parameters, never RACE bytes (CLAUDE.md, Phase 5). Spec: shared/preset-format.md.
///
/// - File `.flyeqlib`: JSON `{"format": "flyeq-library", "version": 1, "presets": [<.flyeq objects>]}`
/// - Link / QR: `flyeq://library?d=<Base64URL>`, binary: version 1, count, then per preset its length (1 byte) and
///   its `SharedPreset.binary()` (each with its own CRC), and a CRC-8 over everything.
public struct PresetLibrary: Equatable, Sendable {
    public var presets: [SharedPreset]

    public static let maxCount = 30
    public static let fileExtension = "flyeqlib"
    public static let typeIdentifier = "io.github.flyeq.library"
    public static let maxFileSize = 512 * 1024
    static let binaryVersion: UInt8 = 1
    /// Longest link still offered as QR code: beyond this the code gets too dense to scan off a screen.
    public static let maxQRLinkLength = 1100

    public init(presets: [SharedPreset]) {
        self.presets = presets
    }

    func validated() throws(PresetError) -> PresetLibrary {
        guard (1...Self.maxCount).contains(presets.count) else { throw .invalid("1 bis \(Self.maxCount) EQs erlaubt") }
        var out: [SharedPreset] = []
        for p in presets { out.append(try p.validated()) }
        return PresetLibrary(presets: out)
    }

    // MARK: Link / QR

    public func binary() throws(PresetError) -> [UInt8] {
        let lib = try validated()
        var out: [UInt8] = [Self.binaryVersion, UInt8(lib.presets.count)]
        for p in lib.presets {
            let b = try p.binary()
            guard b.count <= 255 else { throw .invalid("Preset zu groß") }
            out.append(UInt8(b.count))
            out += b
        }
        out.append(SharedPreset.crc8(out))
        return out
    }

    public init(binary b: [UInt8]) throws(PresetError) {
        guard b.count >= 3 else { throw .notAPreset }
        guard SharedPreset.crc8(Array(b.dropLast())) == b.last else { throw .checksum }
        guard b[0] == Self.binaryVersion else { throw .unsupportedVersion(Int(b[0])) }
        let count = Int(b[1])
        var i = 2, presets: [SharedPreset] = []
        for _ in 0..<count {
            guard i < b.count - 1 else { throw .invalid("Daten zu kurz") }
            let n = Int(b[i])
            i += 1
            guard i + n <= b.count - 1 else { throw .invalid("Daten zu kurz") }
            presets.append(try SharedPreset(binary: Array(b[i..<(i + n)])))
            i += n
        }
        guard i == b.count - 1 else { throw .invalid("überzählige Daten") }
        self = try PresetLibrary(presets: presets).validated()
    }

    public func link() throws(PresetError) -> URL {
        URL(string: "\(SharedPreset.linkScheme)://library?d=\(try binary().base64URL)")!
    }

    /// The link, if it is short enough for a QR code that scans reliably off a screen.
    public func qrLink() -> URL? {
        guard let url = try? link(), url.absoluteString.count <= Self.maxQRLinkLength else { return nil }
        return url
    }

    public static func isLibraryLink(_ url: URL) -> Bool {
        url.scheme?.lowercased() == SharedPreset.linkScheme && url.host()?.lowercased() == "library"
    }

    public init(link url: URL) throws(PresetError) {
        guard Self.isLibraryLink(url),
              let d = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "d" })?.value,
              let data = Data(base64URL: d, maxLength: 16 * 1024) else { throw .notAPreset }
        self = try PresetLibrary(binary: [UInt8](data))
    }

    // MARK: File (.flyeqlib)

    private struct FileModel: Codable {
        var format: String
        var version: Int
        var presets: [SharedPreset.FileModel]
    }

    public func fileData() throws(PresetError) -> Data {
        let lib = try validated()
        var models: [SharedPreset.FileModel] = []
        for p in lib.presets { models.append(try p.fileModel()) }
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { return try e.encode(FileModel(format: "flyeq-library", version: 1, presets: models)) } catch { throw .invalid("JSON") }
    }

    public init(fileData data: Data) throws(PresetError) {
        guard data.count <= Self.maxFileSize else { throw .invalid("Datei zu groß") }
        let m: FileModel
        do { m = try JSONDecoder().decode(FileModel.self, from: data) } catch { throw .notAPreset }
        guard m.format == "flyeq-library" else { throw .notAPreset }
        guard m.version == 1 else { throw .unsupportedVersion(m.version) }
        var presets: [SharedPreset] = []
        for p in m.presets { presets.append(try SharedPreset(fileModel: p)) }
        self = try PresetLibrary(presets: presets).validated()
    }
}
