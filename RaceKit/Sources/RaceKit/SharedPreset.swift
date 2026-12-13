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
        /// 1–10 bands: peaking, low or high shelf (switched-off bands are not shared).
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
    /// The earbuds the EQ was made on, when the sharing device knew them.
    public var origin: Origin?

    /// Where a preset was made: the earbuds' name and a fingerprint of the factory tuning it builds on. A curve is
    /// added to that tuning, so on earbuds tuned differently it keeps its character but does not sound the same.
    public struct Origin: Equatable, Sendable {
        /// Model or Bluetooth name, 1–40 characters.
        public var device: String
        /// Model id from the community table (`CloneModels`, e.g. "tb-pro3-v7") when the user picked one: earbuds with
        /// the same chip can still be tuned differently, so the gallery filters by model. Lowercase a–z, 0–9, "." and
        /// "-", up to 40 characters; ids the app does not know are kept (newer tables).
        public var model: String?
        /// `StockCurve.fingerprint` of the base's factory tuning on those earbuds; nil when unknown or flat.
        public var tuning: UInt32?

        public init(device: String, model: String? = nil, tuning: UInt32?) {
            self.device = device
            self.model = model
            self.tuning = tuning
        }

        static func cleanModel(_ s: String?) -> String? {
            guard let s else { return nil }
            let id = String(s.lowercased().unicodeScalars.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "-" }
                .map(Character.init).prefix(40))
            return id.isEmpty ? nil : id
        }
    }

    public init(name: String, author: String? = nil, base: UInt8?, curve: Curve, theme: Int = 0, chip: String = SharedPreset.chipFamily,
                origin: Origin? = nil) {
        self.name = name
        self.author = author
        self.base = base
        self.curve = curve
        self.theme = theme
        self.chip = chip
        self.origin = origin
    }

    /// How the preset's base tuning compares with the user's own earbuds.
    public enum TuningMatch: Equatable, Sendable {
        /// Flat: the curve does not build on a factory tuning.
        case flat
        /// Made on the same factory tuning: sounds as intended.
        case same
        /// Made on earbuds tuned differently: same character, not the same sound.
        case different
        /// Not known (no origin, older preset, or the user's own tuning not read yet).
        case unknown
    }

    /// Compares the origin's tuning with the user's factory tunings (read from their earbuds).
    public func tuningMatch(stock: [EQPreset: StockCurve]) -> TuningMatch {
        guard let base else { return .flat }
        guard let theirs = origin?.tuning, let preset = EQPreset(rawValue: base), let mine = stock[preset] else { return .unknown }
        return mine.fingerprint == theirs ? .same : .different
    }

    /// Made for the user's earbuds: on the same model (their pick in the community table) or on exactly the same
    /// factory tuning. The tuning catches users who never picked a model and models the table lists twice.
    public func isMade(forModel model: String?, stock: [EQPreset: StockCurve]) -> Bool {
        if let model, origin?.model == model { return true }
        return tuningMatch(stock: stock) == .same
    }

    /// Every value inside the format's limits; names cleaned. Throws for things that cannot be repaired.
    public func validated() throws(PresetError) -> SharedPreset {
        var p = self
        p.name = Self.clean(name)
        guard !p.name.isEmpty else { throw .invalid("name missing") }
        p.author = author.map(Self.clean).flatMap { $0.isEmpty ? nil : $0 }
        if let b = base, b > 4 { throw .invalid("unknown base \(b)") }
        p.theme = min(max(theme, 0), Self.themeCount - 1)
        p.origin = origin.flatMap { o in
            let device = Self.clean(o.device)
            return device.isEmpty ? nil : Origin(device: device, model: Origin.cleanModel(o.model),
                                                 tuning: p.base == nil ? nil : o.tuning)
        }
        switch curve {
        case .basic(let tone):
            guard tone.count == 3 else { throw .invalid("basic needs 3 values, not \(tone.count)") }
            p.curve = .basic(tone.map { min(max($0, -6), 6) })
        case .graphic(let gains):
            guard gains.count == 10 else { throw .invalid("10-band needs 10 values, not \(gains.count)") }
            p.curve = .graphic(gains.map { min(max($0, -12), 12) })
        case .parametric(let all):
            // A band switched off in the editor is not part of the sound, so it is not shared.
            let bands = all.filter(\.enabled)
            guard (1...AirohaPEQ.maxBands).contains(bands.count) else { throw .invalid("\(bands.count) bands (1–10 allowed)") }
            guard bands.allSatisfy({ $0.frequency.isFinite && $0.gain.isFinite && $0.q.isFinite }) else {
                throw .invalid("invalid number in the bands")
            }
            p.curve = .parametric(bands.map { b in
                let c = b.clamped
                return PEQBand(frequency: c.frequency.rounded(), gain: (c.gain * 10).rounded() / 10, q: (c.q * 100).rounded() / 100,
                               kind: c.kind)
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
    /// Version 1 without, version 2 with an origin block; version 3 (since 2026-12-13) always has the origin block
    /// (empty device = none) and a filter type byte per parametric band. Each preset uses the lowest version that
    /// holds it, so older apps keep reading everything without shelves; a shelf they cannot play is refused instead.
    static let binaryVersion: UInt8 = 3

    /// Whether the curve needs version 3 (a shelf band).
    var hasShelves: Bool {
        if case .parametric(let bands) = curve { return bands.contains { $0.kind != .peaking } }
        return false
    }

    static func kindCode(_ k: PEQBand.Kind) -> UInt8 { switch k { case .peaking: 0; case .lowShelf: 1; case .highShelf: 2 } }
    static let kindNames: [PEQBand.Kind: String] = [.lowShelf: "lowShelf", .highShelf: "highShelf"]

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
        let version: UInt8 = p.hasShelves ? 3 : p.origin == nil ? 1 : 2
        var out: [UInt8] = [version]
        let mode: UInt8 = switch p.curve { case .basic: 0; case .graphic: 1; case .parametric: 2 }
        out.append(mode | (p.base ?? 7) << 2)
        out.append(UInt8(p.theme))
        for text in [p.name, p.author ?? ""] {
            let bytes = Self.utf8Prefix(text, 120)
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
                if version >= 3 { out.append(Self.kindCode(b.kind)) }
            }
        }
        if version >= 3 && p.origin == nil {
            out += [0, 0, 0, 0, 0, 0]  // empty origin block
        } else if let o = p.origin {
            for text in [o.device, o.model ?? ""] {
                let bytes = Self.utf8Prefix(text, 120)
                out.append(UInt8(bytes.count))
                out += bytes
            }
            let t = o.tuning ?? 0
            out += [UInt8(t & 0xFF), UInt8(t >> 8 & 0xFF), UInt8(t >> 16 & 0xFF), UInt8(t >> 24)]
        }
        out.append(Self.crc8(out))
        return out
    }

    public init(binary b: [UInt8]) throws(PresetError) {
        guard b.count >= 6 else { throw .notAPreset }
        guard Self.crc8(Array(b.dropLast())) == b.last else { throw .checksum }
        guard (1...Self.binaryVersion).contains(b[0]) else { throw .unsupportedVersion(Int(b[0])) }
        var i = 1
        func take(_ n: Int) throws(PresetError) -> ArraySlice<UInt8> {
            guard n >= 0, i + n <= b.count - 1 else { throw .invalid("data too short") }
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
        let chip = (head >> 5) == 0 ? Self.chipFamily : "unknown (\(head >> 5))"
        let curve: Curve
        switch head & 0x03 {
        case 0: curve = .basic(try take(3).map { Int(Int8(bitPattern: $0)) })
        case 1: curve = .graphic(try take(10).map { Int(Int8(bitPattern: $0)) })
        case 2:
            let n = Int(try take(1).first!)
            var bands: [PEQBand] = []
            let width = b[0] >= 3 ? 6 : 5
            for _ in 0..<min(n, 11) {
                let x = Array(try take(width))
                var kind = PEQBand.Kind.peaking
                if width == 6 {
                    switch x[5] {
                    case 0: kind = .peaking
                    case 1: kind = .lowShelf
                    case 2: kind = .highShelf
                    default: throw .invalid("unknown filter type \(x[5])")
                    }
                }
                bands.append(PEQBand(frequency: Double(UInt16(x[0]) | UInt16(x[1]) << 8),
                                     gain: Double(Int8(bitPattern: x[2])) / 10,
                                     q: Double(UInt16(x[3]) | UInt16(x[4]) << 8) / 100, kind: kind))
            }
            curve = .parametric(bands)
        default: throw .invalid("unknown mode")
        }
        var origin: Origin?
        if b[0] >= 2 {
            let deviceLength = Int(try take(1).first!)
            let device = String(decoding: try take(deviceLength), as: UTF8.self)
            let modelLength = Int(try take(1).first!)
            let model = String(decoding: try take(modelLength), as: UTF8.self)
            let t = Array(try take(4))
            let tuning = UInt32(t[0]) | UInt32(t[1]) << 8 | UInt32(t[2]) << 16 | UInt32(t[3]) << 24
            origin = Origin(device: device, model: model.isEmpty ? nil : model, tuning: tuning == 0 ? nil : tuning)
        }
        guard i == b.count - 1 else { throw .invalid("extra data") }
        guard baseBits <= 4 || baseBits == 7 else { throw .invalid("unknown base \(baseBits)") }
        self = try SharedPreset(name: name, author: author.isEmpty ? nil : author, base: baseBits == 7 ? nil : baseBits,
                                curve: curve, theme: theme, chip: chip, origin: origin).validated()
    }

    /// UTF-8 of `text`, cut to at most `max` bytes between code points (never inside a character's bytes).
    static func utf8Prefix(_ text: String, _ max: Int) -> [UInt8] {
        var out: [UInt8] = []
        for scalar in text.unicodeScalars {
            let b = Array(String(scalar).utf8)
            guard out.count + b.count <= max else { break }
            out += b
        }
        return out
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
        /// `type` only for shelves ("lowShelf", "highShelf"), and then the file is version 2.
        struct Band: Codable { var frequency: Double; var gain: Double; var q: Double; var type: String? }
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
        /// Origin (optional): the earbuds' name, the model id and the tuning fingerprint as 8 hex digits.
        var device: String?
        var model: String?
        var tuning: String?
    }

    func fileModel() throws(PresetError) -> FileModel {
        let p = try validated()
        var m = FileModel(format: "flyeq-preset", version: p.hasShelves ? 2 : 1, chip: p.chip, name: p.name, author: p.author,
                          base: p.base.map(Int.init), mode: "", theme: p.theme)
        m.device = p.origin?.device
        m.model = p.origin?.model
        m.tuning = p.origin?.tuning.map { String(format: "%08x", $0) }
        switch p.curve {
        case .basic(let t): m.mode = "basic"; m.tone = t
        case .graphic(let g): m.mode = "graphic"; m.gains = g
        case .parametric(let b):
            m.mode = "parametric"
            m.bands = b.map { .init(frequency: $0.frequency, gain: $0.gain, q: $0.q, type: Self.kindNames[$0.kind]) }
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
        guard data.count <= Self.maxFileSize else { throw .invalid("file too large") }
        let m: FileModel
        do { m = try JSONDecoder().decode(FileModel.self, from: data) } catch { throw .notAPreset }
        try self.init(fileModel: m)
    }

    init(fileModel m: FileModel) throws(PresetError) {
        guard m.format == "flyeq-preset" else { throw .notAPreset }
        guard (1...2).contains(m.version) else { throw .unsupportedVersion(m.version) }
        if let b = m.base, !(0...4).contains(b) { throw .invalid("unknown base \(b)") }
        let curve: Curve
        switch m.mode {
        case "basic": curve = .basic(m.tone ?? [])
        case "graphic": curve = .graphic(m.gains ?? [])
        case "parametric":
            var bands: [PEQBand] = []
            for b in m.bands ?? [] {
                guard let kind = b.type.map({ t in Self.kindNames.first { $0.value == t }?.key }) ?? .peaking else {
                    throw .invalid("unknown filter type “\(b.type ?? "")”")
                }
                bands.append(PEQBand(frequency: b.frequency, gain: b.gain, q: b.q, kind: kind))
            }
            curve = .parametric(bands)
        default: throw .invalid("unknown mode “\(m.mode)”")
        }
        // A broken fingerprint only loses the comparison, never the preset.
        let tuning = m.tuning.flatMap { $0.count == 8 ? UInt32($0, radix: 16) : nil }
        let origin = m.device.map { Origin(device: $0, model: m.model, tuning: tuning) }
        self = try SharedPreset(name: m.name, author: m.author, base: m.base.map { UInt8($0) }, curve: curve,
                                theme: m.theme ?? 0, chip: m.chip ?? Self.chipFamily, origin: origin).validated()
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
