import Foundation

/// A custom EQ as it is shared: parameters only, never RACE bytes (CLAUDE.md Phase 5, shared/preset-format.md).
/// The app builds the commands itself when applying, with the same limits as in the editor.
public struct SharedPreset: Equatable, Sendable {
    /// Largest `.flyeq` file accepted (a real one is a few hundred bytes).
    public static let maxFileSize = 64 * 1024

    public enum Curve: Equatable, Sendable {
        /// Bass, mids, treble in whole dB (−6…6).
        case basic([Int])
        /// Ten octave bands 32 Hz … 16 kHz in whole dB (−12…12).
        case graphic([Int])
        /// 1–10 peaking bands.
        case parametric([PEQBand])
    }

    public static let chipFamily = "AB157x"
    public static let maxNameLength = 40
    /// Card themes 0–9: 0–7 colour auras, 8 plain light, 9 plain dark (no aura). Older apps clamp 8/9 to 7.
    public static let themeCount = 10
    /// The colour auras (default pick for a new EQ comes from these).
    public static let auraThemeCount = 8
    public static let plainLightTheme = 8
    public static let plainDarkTheme = 9

    public var name: String
    public var author: String?
    /// Factory preset index 0–4 the curve is added to, nil = flat.
    public var base: UInt8?
    public var curve: Curve
    public var theme: Int
    public var chip: String

    public init(name: String, author: String? = nil, base: UInt8?, curve: Curve, theme: Int = 0, chip: String = SharedPreset.chipFamily) {
        self.name = name
        self.author = author
        self.base = base
        self.curve = curve
        self.theme = theme
        self.chip = chip
    }

    /// Every value inside the format's limits; names cleaned. Throws for things that cannot be repaired.
    public func validated() throws(PresetError) -> SharedPreset {
        var p = self
        p.name = Self.clean(name)
        guard !p.name.isEmpty else { throw .invalid("Name fehlt") }
        p.author = author.map(Self.clean).flatMap { $0.isEmpty ? nil : $0 }
        if let b = base, b > 4 { throw .invalid("Basis \(b) unbekannt") }
        p.theme = min(max(theme, 0), Self.themeCount - 1)
        switch curve {
        case .basic(let tone):
            guard tone.count == 3 else { throw .invalid("Einfach braucht 3 Werte, nicht \(tone.count)") }
            p.curve = .basic(tone.map { min(max($0, -6), 6) })
        case .graphic(let gains):
            guard gains.count == 10 else { throw .invalid("10-Band braucht 10 Werte, nicht \(gains.count)") }
            p.curve = .graphic(gains.map { min(max($0, -12), 12) })
        case .parametric(let bands):
            guard (1...AirohaPEQ.maxBands).contains(bands.count) else { throw .invalid("\(bands.count) Bänder (1–10 erlaubt)") }
            guard bands.allSatisfy({ $0.frequency.isFinite && $0.gain.isFinite && $0.q.isFinite }) else {
                throw .invalid("ungültige Zahl in den Bändern")
            }
            p.curve = .parametric(bands.map { b in
                let c = b.clamped
                return PEQBand(frequency: c.frequency.rounded(), gain: (c.gain * 10).rounded() / 10, q: (c.q * 100).rounded() / 100)
            })
        }
        return p
    }

    /// Whether the preset was made for the chip family FlyEQ writes to.
    public var matchesChip: Bool { chip.uppercased() == Self.chipFamily.uppercased() }

    static func clean(_ s: String) -> String {
        let scalars = s.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let text = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
        return String(text.prefix(maxNameLength))
    }
}

public enum PresetError: Error, Equatable, Sendable {
    case invalid(String)
    case unsupportedVersion(Int)
    case notAPreset
    case checksum
}

// MARK: - Link / QR (binary)

extension SharedPreset {
    public static let linkScheme = "flyeq"
    static let binaryVersion: UInt8 = 1

    /// `flyeq://preset?d=…` for QR codes and links.
    public func link() throws(PresetError) -> URL {
        let d = try binary().base64URL
        return URL(string: "\(Self.linkScheme)://preset?d=\(d)")!
    }

    /// Reads a `flyeq://preset?d=…` link.
    public init(link url: URL) throws(PresetError) {
        guard url.scheme?.lowercased() == Self.linkScheme, url.host()?.lowercased() == "preset",
              let d = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "d" })?.value,
              let data = Data(base64URL: d) else { throw .notAPreset }
        self = try SharedPreset(binary: [UInt8](data))
    }

    public func binary() throws(PresetError) -> [UInt8] {
        let p = try validated()
        var out: [UInt8] = [Self.binaryVersion]
        let mode: UInt8 = switch p.curve { case .basic: 0; case .graphic: 1; case .parametric: 2 }
        out.append(mode | (p.base ?? 7) << 2)
        out.append(UInt8(p.theme))
        for text in [p.name, p.author ?? ""] {
            let bytes = Array(text.utf8.prefix(120))
            out.append(UInt8(bytes.count))
            out += bytes
        }
        switch p.curve {
        case .basic(let v), .graphic(let v):
            out += v.map { UInt8(bitPattern: Int8($0)) }
        case .parametric(let bands):
            out.append(UInt8(bands.count))
            for b in bands {
                let f = UInt16(b.frequency.rounded()), q = UInt16((b.q * 100).rounded())
                out += [UInt8(f & 0xFF), UInt8(f >> 8), UInt8(bitPattern: Int8((b.gain * 10).rounded())), UInt8(q & 0xFF), UInt8(q >> 8)]
            }
        }
        out.append(Self.crc8(out))
        return out
    }

    public init(binary b: [UInt8]) throws(PresetError) {
        guard b.count >= 6 else { throw .notAPreset }
        guard Self.crc8(Array(b.dropLast())) == b.last else { throw .checksum }
        guard b[0] == Self.binaryVersion else { throw .unsupportedVersion(Int(b[0])) }
        var i = 1
        func take(_ n: Int) throws(PresetError) -> ArraySlice<UInt8> {
            guard n >= 0, i + n <= b.count - 1 else { throw .invalid("Daten zu kurz") }
            defer { i += n }
            return b[i..<(i + n)]
        }
        let head = try take(1).first!
        let theme = Int(try take(1).first!)
        let nameLength = Int(try take(1).first!)
        let name = String(decoding: try take(nameLength), as: UTF8.self)
        let authorLength = Int(try take(1).first!)
        let author = String(decoding: try take(authorLength), as: UTF8.self)
        let baseBits = (head >> 2) & 0x07
        let chip = (head >> 5) == 0 ? Self.chipFamily : "unbekannt (\(head >> 5))"
        let curve: Curve
        switch head & 0x03 {
        case 0: curve = .basic(try take(3).map { Int(Int8(bitPattern: $0)) })
        case 1: curve = .graphic(try take(10).map { Int(Int8(bitPattern: $0)) })
        case 2:
            let n = Int(try take(1).first!)
            var bands: [PEQBand] = []
            for _ in 0..<min(n, 11) {
                let x = Array(try take(5))
                bands.append(PEQBand(frequency: Double(UInt16(x[0]) | UInt16(x[1]) << 8),
                                     gain: Double(Int8(bitPattern: x[2])) / 10,
                                     q: Double(UInt16(x[3]) | UInt16(x[4]) << 8) / 100))
            }
            curve = .parametric(bands)
        default: throw .invalid("Stufe unbekannt")
        }
        guard i == b.count - 1 else { throw .invalid("überzählige Daten") }
        guard baseBits <= 4 || baseBits == 7 else { throw .invalid("Basis \(baseBits) unbekannt") }
        self = try SharedPreset(name: name, author: author.isEmpty ? nil : author, base: baseBits == 7 ? nil : baseBits,
                                curve: curve, theme: theme, chip: chip).validated()
    }

    /// CRC-8, polynomial 0x07, init 0.
    static func crc8(_ bytes: [UInt8]) -> UInt8 {
        var c: UInt8 = 0
        for byte in bytes {
            c ^= byte
            for _ in 0..<8 { c = c & 0x80 != 0 ? (c << 1) ^ 0x07 : c << 1 }
        }
        return c
    }
}

// MARK: - File (.flyeq, JSON)

extension SharedPreset {
    public static let fileExtension = "flyeq"
    public static let typeIdentifier = "io.github.flyeq.preset"

    struct FileModel: Codable {
        struct Band: Codable { var frequency: Double; var gain: Double; var q: Double }
        var format: String
        var version: Int
        var chip: String?
        var name: String
        var author: String?
        var base: Int?
        var mode: String
        var tone: [Int]?
        var gains: [Int]?
        var bands: [Band]?
        var theme: Int?
    }

    func fileModel() throws(PresetError) -> FileModel {
        let p = try validated()
        var m = FileModel(format: "flyeq-preset", version: 1, chip: p.chip, name: p.name, author: p.author,
                          base: p.base.map(Int.init), mode: "", theme: p.theme)
        switch p.curve {
        case .basic(let t): m.mode = "basic"; m.tone = t
        case .graphic(let g): m.mode = "graphic"; m.gains = g
        case .parametric(let b): m.mode = "parametric"; m.bands = b.map { .init(frequency: $0.frequency, gain: $0.gain, q: $0.q) }
        }
        return m
    }

    public func fileData() throws(PresetError) -> Data {
        let m = try fileModel()
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { return try e.encode(m) } catch { throw .invalid("JSON") }
    }

    public init(fileData data: Data) throws(PresetError) {
        guard data.count <= Self.maxFileSize else { throw .invalid("Datei zu groß") }
        let m: FileModel
        do { m = try JSONDecoder().decode(FileModel.self, from: data) } catch { throw .notAPreset }
        try self.init(fileModel: m)
    }

    init(fileModel m: FileModel) throws(PresetError) {
        guard m.format == "flyeq-preset" else { throw .notAPreset }
        guard m.version == 1 else { throw .unsupportedVersion(m.version) }
        if let b = m.base, !(0...4).contains(b) { throw .invalid("Basis \(b) unbekannt") }
        let curve: Curve
        switch m.mode {
        case "basic": curve = .basic(m.tone ?? [])
        case "graphic": curve = .graphic(m.gains ?? [])
        case "parametric": curve = .parametric((m.bands ?? []).map { PEQBand(frequency: $0.frequency, gain: $0.gain, q: $0.q) })
        default: throw .invalid("Stufe „\(m.mode)“ unbekannt")
        }
        self = try SharedPreset(name: m.name, author: m.author, base: m.base.map { UInt8($0) }, curve: curve,
                                theme: m.theme ?? 0, chip: m.chip ?? Self.chipFamily).validated()
    }
}

// MARK: - Base64URL

extension Array where Element == UInt8 {
    var base64URL: String {
        Data(self).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

extension Data {
    init?(base64URL s: String, maxLength: Int = 1024) {
        guard s.count < maxLength, s.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }), s.allSatisfy(\.isASCII) else { return nil }
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        self.init(base64Encoded: t)
    }
}
