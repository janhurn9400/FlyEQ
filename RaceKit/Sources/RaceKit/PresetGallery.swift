import Foundation

/// The preset gallery: community EQs in the FlyEQ repository (`gallery/index.json`), read over plain HTTPS from
/// GitHub. Each entry carries an ordinary `.flyeq` preset and goes through the same validation as an import, so the
/// gallery can never hold anything but EQ values. New presets come in as GitHub issues (`submission`), which the
/// maintainer reviews and adds with `tools/gallery_add.py`. Format: `shared/preset-format.md` › "Gallery".
/// Android mirror: `PresetGallery.kt`.
public struct PresetGallery: Equatable, Sendable {
    public struct Entry: Equatable, Sendable, Identifiable {
        /// Stable, unique within the gallery (lowercase letters, digits, dashes).
        public let id: String
        /// When it was added, `YYYY-MM-DD`.
        public let added: String
        /// GitHub account that submitted it (taken from the issue, so it is the real author).
        public let github: String
        /// What the EQ is for or how it is tuned, up to `maxDescription` characters; empty when missing.
        public let description: String
        /// One of FlyEQ's own starter presets; everything else was submitted by the community.
        public let official: Bool
        public let preset: SharedPreset

        public init(id: String, added: String, github: String, description: String, official: Bool, preset: SharedPreset) {
            self.id = id
            self.added = added
            self.github = github
            self.description = description
            self.official = official
            self.preset = preset
        }
    }

    public static let format = "flyeq-gallery"
    public static let version = 1
    public static let url = URL(string: "https://raw.githubusercontent.com/janhurn9400/FlyEQ/main/gallery/index.json")!
    /// Far more than the gallery will hold; anything bigger is not a gallery.
    public static let maxFileSize = 1024 * 1024
    public static let maxEntries = 1000
    public static let maxDescription = 140

    /// Newest first.
    public let entries: [Entry]

    public init(entries: [Entry]) {
        self.entries = entries
    }

    /// Reads `index.json`. Entries that are broken, duplicated or not valid presets are left out; the file as a
    /// whole must have the right format and a version this app understands.
    public init(data: Data) throws(PresetError) {
        guard data.count <= Self.maxFileSize,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["format"] as? String == Self.format,
              let version = root["version"] as? Int,
              let list = root["presets"] as? [Any] else { throw .notAPreset }
        guard version <= Self.version else { throw .unsupportedVersion(version) }
        var seen = Set<String>()
        var out: [Entry] = []
        for item in list.prefix(Self.maxEntries) {
            guard let o = item as? [String: Any],
                  let id = o["id"] as? String, Self.isValidID(id), !seen.contains(id),
                  let added = o["added"] as? String, Self.isValidDate(added),
                  let github = o["github"] as? String, Self.isValidLogin(github),
                  let p = o["preset"], JSONSerialization.isValidJSONObject(p),
                  let presetData = try? JSONSerialization.data(withJSONObject: p),
                  let preset = try? SharedPreset(fileData: presetData) else { continue }
            seen.insert(id)
            let description = Self.cleanDescription(o["description"] as? String ?? "")
            out.append(Entry(id: id, added: added, github: github, description: description,
                             official: o["official"] as? Bool ?? false, preset: preset))
        }
        // Stable order: newest first, then as listed.
        entries = out.enumerated().sorted { a, b in
            a.element.added != b.element.added ? a.element.added > b.element.added : a.offset < b.offset
        }.map(\.element)
    }

    /// Entries whose name, author, GitHub name or description contains `text` (case and accents ignored); all for an empty search.
    public func search(_ text: String) -> [Entry] {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return entries }
        return entries.filter { e in
            [e.preset.name, e.preset.author ?? "", e.github, e.description].contains {
                $0.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    static func isValidID(_ s: String) -> Bool {
        (1...60).contains(s.count) && s.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") }
    }

    /// GitHub's rule: 1–39 letters, digits or single inner dashes.
    static func isValidLogin(_ s: String) -> Bool {
        (1...39).contains(s.count) && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            && !s.hasPrefix("-") && !s.hasSuffix("-") && !s.contains("--")
    }

    /// One line, no control characters, at most `maxDescription` characters.
    public static func cleanDescription(_ s: String) -> String {
        let flat = s.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : String($0) }.joined()
        let collapsed = flat.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return String(collapsed.prefix(maxDescription))
    }

    static func isValidDate(_ s: String) -> Bool {
        let parts = s.split(separator: "-", omittingEmptySubsequences: false)
        return parts.count == 3 && parts.map(\.count) == [4, 2, 2] && parts.allSatisfy { $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }
    }
}

extension IssueLink {
    /// "Submit to Gallery": a prefilled issue with the description, the preset as `.flyeq` JSON and as a link. The user reviews it on
    /// GitHub and presses "Create" themself; the app sends nothing.
    public static func gallerySubmission(_ preset: SharedPreset, description: String) throws(PresetError) -> IssueLink {
        let p = try preset.validated()
        let about = PresetGallery.cleanDescription(description)
        guard !about.isEmpty else { throw .invalid("description") }
        let json = String(decoding: try p.fileData(), as: UTF8.self)
        let link = try p.link().absoluteString
        let title = "Gallery: \(p.name)"
        let body = """
            Please add this EQ to the FlyEQ gallery.

            **Name:** \(p.name)
            **Description:** \(about)

            <!-- Your GitHub name is shown in the gallery as the author. -->

            ```json
            \(json)
            ```

            Link: `\(link)`
            """
        return IssueLink(url: makeURL(title: title, body: body), title: title, body: body, shortened: false)
    }
}
