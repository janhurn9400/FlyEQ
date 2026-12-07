import Foundation

/// All of a user's own EQs, for moving them to another device ("Transfer to another device").
/// Built from `SharedPreset`s only: EQ parameters, never RACE bytes (CLAUDE.md, Phase 5). Spec: shared/preset-format.md.
///
/// - File `.flyeqlib`: JSON `{"format": "flyeq-library", "version": 1, "presets": [<.flyeq objects>]}`
/// - Link / QR: `flyeq://library?d=<Base64URL>`, binary: version 1, count, then per preset its length (1 byte) and
///   its `SharedPreset.binary()` (each with its own CRC), and a CRC-8 over everything. Version 2 adds the Personal
///   Tuning block (`Tuning`) before the CRC.
public struct PresetLibrary: Equatable, Sendable {
    public var presets: [SharedPreset]
    /// The Personal Tuning of the device it comes from: the same person's other device should sound the same, and
    /// EQs saved to the earbuds with it baked in are recognised there. Only in a transfer, never in a shared preset.
    public var tuning: Tuning?

    /// The hearing test's result as it travels: quietest level heard per `HearingProfile.frequencies` (dBFS, in
    /// 0.5 dB steps), the frequencies not heard at all, the strength (0…1 in tenths) and whether it is on.
    public struct Tuning: Codable, Equatable, Sendable {
        public var left: [Double]
        public var right: [Double]
        public var notHeard: [Double]
        public var strength: Double
        public var enabled: Bool

        public init(left: [Double], right: [Double], notHeard: [Double], strength: Double, enabled: Bool) {
            self.left = left
            self.right = right
            self.notHeard = notHeard
            self.strength = strength
            self.enabled = enabled
        }

        /// Checked and rounded to what the link can carry, so file and link give the same tuning.
        func validated() throws(PresetError) -> Tuning {
            let f = HearingProfile.frequencies
            guard left.count == f.count, right.count == f.count,
                  (left + right).allSatisfy({ $0.isFinite && (-127.5...0).contains($0) }),
                  strength.isFinite, (0...1).contains(strength),
                  notHeard.allSatisfy(f.contains) else { throw .invalid("personal tuning") }
            func half(_ v: Double) -> Double { (v * 2).rounded() / 2 }
            return Tuning(left: left.map(half), right: right.map(half), notHeard: f.filter(notHeard.contains),
                          strength: (strength * 10).rounded() / 10, enabled: enabled)
        }

        static let marker: UInt8 = 0x54  // "T"

        var binary: [UInt8] {
            let f = HearingProfile.frequencies
            let mask = f.indices.reduce(UInt8(0)) { m, i in notHeard.contains(f[i]) ? m | (1 << i) : m }
            return [Self.marker, enabled ? 1 : 0, UInt8((strength * 10).rounded())]
                + (left + right).map { UInt8((-$0 * 2).rounded()) } + [mask]
        }

        static var binaryCount: Int { 4 + 2 * HearingProfile.frequencies.count }

        init(binary b: ArraySlice<UInt8>) throws(PresetError) {
            let f = HearingProfile.frequencies, n = f.count
            let b = Array(b)
            guard b.count == Self.binaryCount, b[0] == Self.marker, b[1] <= 1, b[2] <= 10 else { throw .invalid("personal tuning") }
            let levels = b[3..<(3 + 2 * n)].map { -Double($0) / 2 }
            let mask = b[3 + 2 * n]
            self = try Tuning(left: Array(levels[0..<n]), right: Array(levels[n...]),
                              notHeard: f.indices.filter { mask & (1 << $0) != 0 }.map { f[$0] },
                              strength: Double(b[2]) / 10, enabled: b[1] == 1).validated()
        }
    }

    public static let maxCount = 30
    public static let fileExtension = "flyeqlib"
    public static let typeIdentifier = "io.github.flyeq.library"
    public static let maxFileSize = 512 * 1024
    /// Newest link version this app reads (2: with Personal Tuning).
    static let binaryVersion: UInt8 = 2
    /// Longest link still offered as QR code: beyond this the code gets too dense to scan off a screen.
    public static let maxQRLinkLength = 1100

    public init(presets: [SharedPreset], tuning: Tuning? = nil) {
        self.presets = presets
        self.tuning = tuning
    }

    func validated() throws(PresetError) -> PresetLibrary {
        guard (1...Self.maxCount).contains(presets.count) else { throw .invalid("1 to \(Self.maxCount) EQs allowed") }
        var out: [SharedPreset] = []
        for p in presets { out.append(try p.validated()) }
        return PresetLibrary(presets: out, tuning: try tuning?.validated())
    }

    // MARK: Link / QR

    public func binary() throws(PresetError) -> [UInt8] {
        let lib = try validated()
        var out: [UInt8] = [lib.tuning == nil ? 1 : 2, UInt8(lib.presets.count)]
        for p in lib.presets {
            let b = try p.binary()
            guard b.count <= 255 else { throw .invalid("preset too large") }
            out.append(UInt8(b.count))
            out += b
        }
        if let tuning = lib.tuning { out += tuning.binary }
        out.append(SharedPreset.crc8(out))
        return out
    }

    public init(binary b: [UInt8]) throws(PresetError) {
        guard b.count >= 3 else { throw .notAPreset }
        guard SharedPreset.crc8(Array(b.dropLast())) == b.last else { throw .checksum }
        guard (1...Self.binaryVersion).contains(b[0]) else { throw .unsupportedVersion(Int(b[0])) }
        let count = Int(b[1])
        var i = 2, presets: [SharedPreset] = []
        for _ in 0..<count {
            guard i < b.count - 1 else { throw .invalid("data too short") }
            let n = Int(b[i])
            i += 1
            guard i + n <= b.count - 1 else { throw .invalid("data too short") }
            presets.append(try SharedPreset(binary: Array(b[i..<(i + n)])))
            i += n
        }
        var tuning: Tuning?
        if b[0] == 2 {
            guard i + Tuning.binaryCount <= b.count - 1 else { throw .invalid("data too short") }
            tuning = try Tuning(binary: b[i..<(i + Tuning.binaryCount)])
            i += Tuning.binaryCount
        }
        guard i == b.count - 1 else { throw .invalid("extra data") }
        self = try PresetLibrary(presets: presets, tuning: tuning).validated()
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
        /// Optional, so files without it stay version 1 and older apps still read the EQs.
        var tuning: Tuning?
    }

    public func fileData() throws(PresetError) -> Data {
        let lib = try validated()
        var models: [SharedPreset.FileModel] = []
        for p in lib.presets { models.append(try p.fileModel()) }
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { return try e.encode(FileModel(format: "flyeq-library", version: 1, presets: models, tuning: lib.tuning)) } catch { throw .invalid("JSON") }
    }

    public init(fileData data: Data) throws(PresetError) {
        guard data.count <= Self.maxFileSize else { throw .invalid("file too large") }
        let m: FileModel
        do { m = try JSONDecoder().decode(FileModel.self, from: data) } catch { throw .notAPreset }
        guard m.format == "flyeq-library" else { throw .notAPreset }
        guard m.version == 1 else { throw .unsupportedVersion(m.version) }
        var presets: [SharedPreset] = []
        for p in m.presets { presets.append(try SharedPreset(fileModel: p)) }
        self = try PresetLibrary(presets: presets, tuning: m.tuning).validated()
    }
}
