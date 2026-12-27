import Foundation

/// Reads EQ curves people post as text (shared/eq-import.md):
/// - Equalizer APO / AutoEQ / Squiglink parametric filters (`Filter 1: ON PK Fc 105 Hz Gain 2.4 dB Q 0.70`),
/// - AirReps Studio share codes (`AIRREPS-EQ1:<Base64 JSON>`) and, since Studio 2.0, its links (`…#eq=2.<Base64URL JSON>`).
/// The result is a parametric preset on the flat base (these curves replace the buds' tuning, they are not meant to be
/// added to a factory preset), except a Studio link made on top of the earbuds' own sound; it goes through the normal import preview. Values are clamped to the editor's limits;
/// what does not fit (low/high pass, notch, more than 10 filters, switched-off filters) is counted, not guessed.
public enum EQTextImport {
    /// Largest text accepted (an AutoEQ file is about 1 KB).
    public static let maxLength = 64 * 1024

    public struct Result: Equatable, Sendable {
        public enum Source: String, Sendable { case parametricText, airRepsCode }
        public var source: Source
        public var preset: SharedPreset
        /// The `Preamp:` line, if any. FlyEQ sets the level itself (level matching), so it is reported, not applied.
        public var preamp: Double?
        /// Filters left out because more than 10 were given.
        public var dropped: Int
        /// Filters of a type FlyEQ cannot play (low/high pass, notch, all pass, band pass).
        public var unsupported: Int
        /// Filters marked OFF.
        public var switchedOff: Int
    }

    public enum Failure: Error, Equatable, Sendable {
        /// Nothing that looks like filters or a share code.
        case nothingFound
        /// Equalizer APO's `GraphicEQ:` line: a measured curve, not filters.
        case graphicEQ
        /// Filters were found, but none FlyEQ can play.
        case onlyUnsupported
        /// An AirReps code that does not decode.
        case brokenCode
        case tooLong
    }

    public static let airRepsPrefix = "AIRREPS-EQ1:"

    /// `name`: used when the text names nothing itself (e.g. the file name without extension).
    public static func parse(_ text: String, name: String? = nil) throws(Failure) -> Result {
        guard text.utf8.count <= maxLength else { throw .tooLong }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = trimmed.range(of: airRepsPrefix, options: .caseInsensitive) {
            let code = trimmed[r.upperBound...].prefix { !$0.isWhitespace }
            return try airReps(String(code), fallbackName: name)
        }
        if let code = linkCode(in: trimmed) { return try airRepsLink(code, fallbackName: name) }
        return try parametric(trimmed, fallbackName: name)
    }

    // MARK: - Equalizer APO / AutoEQ

    static func parametric(_ text: String, fallbackName: String?) throws(Failure) -> Result {
        var bands: [PEQBand] = []
        var preamp: Double?
        var unsupported = 0, switchedOff = 0, filters = 0
        var sawGraphic = false
        var comment: String?
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                let c = line.dropFirst().trimmingCharacters(in: .whitespaces)
                if comment == nil, !c.isEmpty { comment = c }
                continue
            }
            let lower = line.lowercased()
            if lower.hasPrefix("graphiceq") { sawGraphic = true; continue }
            if lower.hasPrefix("preamp") {
                preamp = number(after: "preamp", in: line)
                continue
            }
            guard lower.hasPrefix("filter") else { continue }
            // "Filter 1: ON PK Fc 105 Hz Gain 2.4 dB Q 0.70" (the number and colon are optional).
            let words = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard let onIndex = words.firstIndex(where: { ["ON", "OFF"].contains($0.uppercased()) }),
                  onIndex + 1 < words.count else { continue }
            filters += 1
            let kind: PEQBand.Kind
            switch words[onIndex + 1].uppercased() {
            case "PK", "PEQ", "PEAKING": kind = .peaking
            case "LS", "LSC", "LOWSHELF": kind = .lowShelf
            case "HS", "HSC", "HIGHSHELF": kind = .highShelf
            default: unsupported += 1; continue
            }
            guard words[onIndex].uppercased() == "ON" else { switchedOff += 1; continue }
            let rest = words[(onIndex + 2)...].joined(separator: " ")
            guard var f = number(after: "fc", in: rest), let g = number(after: "gain", in: rest) else { continue }
            if rest.range(of: #"(?i)\bfc\s+[-+]?[\d.,]+\s*k"#, options: .regularExpression) != nil { f *= 1000 }
            // Q given, else from the bandwidth in octaves, else Equalizer APO's defaults.
            var q = number(after: "q", in: rest)
            if q == nil, let bw = number(after: "bw oct", in: rest), bw > 0 {
                q = sqrt(pow(2, bw)) / (pow(2, bw) - 1)
            }
            let band = PEQBand(frequency: f, gain: g, q: q ?? (kind == .peaking ? 1.41 : 0.71), kind: kind)
            guard band.frequency.isFinite, band.gain.isFinite, band.q.isFinite, band.q > 0 else { continue }
            bands.append(band.clamped)
        }
        if bands.isEmpty {
            if sawGraphic { throw .graphicEQ }
            if filters > 0, unsupported + switchedOff == filters { throw .onlyUnsupported }
            throw .nothingFound
        }
        let kept = Array(bands.prefix(AirohaPEQ.maxBands))
        let name = fallbackName.flatMap(cleanName) ?? comment.flatMap(cleanName) ?? "Imported EQ"
        let preset = SharedPreset(name: name, base: nil, curve: .parametric(kept))
        guard let valid = try? preset.validated() else { throw .nothingFound }
        return Result(source: .parametricText, preset: valid, preamp: preamp, dropped: bands.count - kept.count,
                      unsupported: unsupported, switchedOff: switchedOff)
    }

    /// The number after `keyword` (case-insensitive), with "," or "." as the decimal mark.
    static func number(after keyword: String, in text: String) -> Double? {
        let pattern = #"(?i)\b"# + NSRegularExpression.escapedPattern(for: keyword).replacingOccurrences(of: " ", with: #"\s+"#)
            + #"\s*:?\s*([-+]?(?:\d+(?:[.,]\d+)?|[.,]\d+))"#
        guard let r = text.range(of: pattern, options: .regularExpression) else { return nil }
        let match = String(text[r])
        guard let n = match.range(of: #"[-+]?(?:\d+(?:[.,]\d+)?|[.,]\d+)$"#, options: .regularExpression) else { return nil }
        return Double(match[n].replacingOccurrences(of: ",", with: "."))
    }

    // MARK: - AirReps Studio share code

    /// `AIRREPS-EQ1:` + Base64 of `{"v":1,"n":"name","b":[[freq, gain, q, enabled, "ls"|"hs"?], …]}`.
    static func airReps(_ code: String, fallbackName: String?) throws(Failure) -> Result {
        var b64 = code.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64), data.count <= 8 * 1024,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["b"] as? [[Any]], !rows.isEmpty else { throw .brokenCode }
        var bands: [PEQBand] = []
        var switchedOff = 0
        for row in rows {
            guard row.count >= 3, let f = (row[0] as? NSNumber)?.doubleValue, let g = (row[1] as? NSNumber)?.doubleValue,
                  let q = (row[2] as? NSNumber)?.doubleValue else { throw .brokenCode }
            if row.count > 3, let on = row[3] as? NSNumber, on.intValue == 0 { switchedOff += 1; continue }
            let kind: PEQBand.Kind = switch (row.count > 4 ? row[4] as? String : nil)?.lowercased() {
            case "ls", "lowshelf": .lowShelf
            case "hs", "highshelf": .highShelf
            default: .peaking
            }
            guard f.isFinite, g.isFinite, q.isFinite, q > 0 else { throw .brokenCode }
            bands.append(PEQBand(frequency: f, gain: g, q: q, kind: kind).clamped)
        }
        guard !bands.isEmpty else { throw .onlyUnsupported }
        let kept = Array(bands.prefix(AirohaPEQ.maxBands))
        let name = (json["n"] as? String).flatMap(cleanName) ?? fallbackName.flatMap(cleanName) ?? "AirReps EQ"
        guard let valid = try? SharedPreset(name: name, base: nil, curve: .parametric(kept)).validated() else { throw .brokenCode }
        return Result(source: .airRepsCode, preset: valid, preamp: nil, dropped: bands.count - kept.count,
                      unsupported: 0, switchedOff: switchedOff)
    }

    /// A Studio 2 link anywhere in the text, for the places that take links ("Paste link").
    public static func studioLink(in text: String) -> URL? {
        guard let r = text.range(of: #"https://[^\s<>"')\]]*[#&]eq=2\.[A-Za-z0-9_-]+"#, options: .regularExpression) else { return nil }
        return URL(string: String(text[r]))
    }

    /// The Base64URL part of a Studio 2 link anywhere in the text (`#eq=2.…`), or of the bare code (`2.…`, JSON inside).
    static func linkCode(in text: String) -> String? {
        if let m = text.firstMatch(of: /[#&]eq=2\.([A-Za-z0-9_-]+)/) { return String(m.output.1) }
        if let m = text.wholeMatch(of: /2\.(eyJ[A-Za-z0-9_-]+)/) { return String(m.output.1) }
        return nil
    }

    /// Studio's usual ten bands; its links name only the bands that differ.
    static let linkFrequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    /// `{"n":"name","g":[gain × 10, …],"x":[[index, Hz, Q × 100, type, on], …],"b":1|0,"m":"model"}`: type 0 peaking,
    /// 1 low shelf, 2 high shelf; b 1 = on top of the earbuds' own sound.
    static func airRepsLink(_ code: String, fallbackName: String?) throws(Failure) -> Result {
        guard let data = Data(base64URL: code, maxLength: 4096),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let gains = json["g"] as? [Any], !gains.isEmpty, gains.count <= AirohaPEQ.maxBands else { throw .brokenCode }
        var special: [Int: [Double]] = [:]
        for row in json["x"] as? [Any] ?? [] {
            guard let row = row as? [NSNumber], row.count >= 5 else { throw .brokenCode }
            special[row[0].intValue] = row.map(\.doubleValue)
        }
        var bands: [PEQBand] = []
        var switchedOff = 0
        for (i, gain) in gains.enumerated() {
            guard let g = (gain as? NSNumber)?.doubleValue else { throw .brokenCode }
            let usualQ = i == 0 || i == linkFrequencies.count - 1 ? 1 : 1.41
            let row = special[i] ?? [Double(i), linkFrequencies[i], usualQ * 100, 0, 1]
            guard g.isFinite, row[1].isFinite, row[2].isFinite, row[2] > 0 else { throw .brokenCode }
            if row[4] == 0 { switchedOff += 1; continue }
            let kind: PEQBand.Kind = row[3] == 1 ? .lowShelf : row[3] == 2 ? .highShelf : .peaking
            bands.append(PEQBand(frequency: row[1], gain: g / 10, q: row[2] / 100, kind: kind).clamped)
        }
        guard !bands.isEmpty else { throw .onlyUnsupported }
        let onTop = (json["b"] as? NSNumber)?.intValue == 1
        let name = (json["n"] as? String).flatMap(cleanName) ?? fallbackName.flatMap(cleanName) ?? "AirReps EQ"
        guard let valid = try? SharedPreset(name: name, base: onTop ? EQPreset.slEQ.rawValue : nil,
                                            curve: .parametric(bands)).validated() else { throw .brokenCode }
        return Result(source: .airRepsCode, preset: valid, preamp: nil, dropped: 0, unsupported: 0, switchedOff: switchedOff)
    }

    static func cleanName(_ s: String) -> String? {
        let c = SharedPreset.clean(s)
        return c.isEmpty ? nil : c
    }
}
