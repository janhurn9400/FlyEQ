import Foundation

/// A prefilled "new issue" link on GitHub for the report on earbuds without RACE. The app only opens it in the browser:
/// the user reads it there and presses "Create" themself. No token, no API, nothing sent by the app.
/// Android mirror: `IssueLink.kt` (same steps, same limit).
public struct IssueLink: Sendable {
    public static let newIssue = URL(string: "https://github.com/janhurn9400/FlyEQ/issues/new")!
    /// GitHub (and some browsers) refuse much longer links; stay well below.
    public static let maxLength = 7_500

    public let url: URL
    public let title: String
    public let body: String
    /// The report did not fit: the body holds a shortened version and asks to attach the saved file.
    public let shortened: Bool

    /// Tries, in order: the full report, the same without indentation, the services without their characteristics,
    /// then fewer devices, until the link fits.
    public static func unknownEarbuds(_ report: Diagnostics, maxLength: Int = maxLength) -> IssueLink {
        let unknown = report.unknownDevices
        let model = [unknown?.earbuds, unknown?.devices.first?.name]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
        let title = "Unknown earbuds: \(model ?? "no Airoha RACE")"
        let intro = """
            **Earbuds:** \(unknown?.earbuds ?? "–")
            **Platform:** \(report.platform ?? "–")

            Report from FlyEQ ("Unknown earbuds: create report"), collected read only.

            """
        let note = """
            > [!NOTE]
            > The report was shortened to fit into the link. Please attach the saved file `\(report.fileName)`.

            """
        // A per-device summary so the reader never has to guess which earbuds a read answer belongs to, and a warning
        // when several pairs were connected at once (issue #13).
        let summary = unknown?.deviceSummaryMarkdown() ?? ""

        var candidates: [(json: String, shortened: Bool)] = [(json(report, pretty: true), false), (json(report, pretty: false), false)]
        var reduced = report
        reduced.unknownDevices?.devices = (unknown?.devices ?? []).map { d in
            var d = d
            d.services = d.services?.map { GATTService(uuid: $0.uuid, primary: $0.primary, characteristics: []) }
            return d
        }
        candidates.append((json(reduced, pretty: false), true))
        var fewer = reduced
        while let devices = fewer.unknownDevices?.devices, !devices.isEmpty {
            fewer.unknownDevices?.devices.removeLast()
            candidates.append((json(fewer, pretty: false), true))
        }

        var last: IssueLink?
        for c in candidates {
            let body = (c.shortened ? intro + note : intro) + summary + "\n```json\n" + c.json + "\n```\n"
            let link = IssueLink(url: makeURL(title: title, body: body), title: title, body: body, shortened: c.shortened)
            if link.url.absoluteString.count <= maxLength { return link }
            last = link
        }
        return last!
    }

    /// Every "Describe your sound" wish FlyEQ could not read, in one issue: newest first, as many as fit into the link.
    /// `app`: version and system. The wishes stand in a code block, so nothing in them acts as Markdown or a mention.
    public static func unreadWishes(_ wishes: [String], app: String, maxLength: Int = maxLength) -> IssueLink {
        var seen = Set<String>()
        let lines = wishes.map {
            $0.replacingOccurrences(of: "`", with: "'").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        func link(_ count: Int) -> IssueLink {
            let left = lines.count - count
            let title = "Describe your sound: \(count) \(count == 1 ? "wish" : "wishes") not understood"
            let body = """
                **App:** FlyEQ \(app)

                Wishes "Describe your sound" did not understand:

                ```text
                \(lines.prefix(count).joined(separator: "\n"))
                ```

                """ + (left > 0 ? "\n\(left) older did not fit into the link.\n" : "")
            return IssueLink(url: makeURL(title: title, body: body), title: title, body: body, shortened: left > 0)
        }
        var count = lines.count
        while count > 1, link(count).url.absoluteString.count > maxLength { count -= 1 }
        return link(count)
    }

    /// "Report a problem" on the help page. `words`: what was typed there, in a code block so nothing in it acts as Markdown.
    public static func problem(_ words: String, earbuds: String, firmware: String?, app: String) -> IssueLink {
        let said = String(words.replacingOccurrences(of: "`", with: "'").trimmingCharacters(in: .whitespacesAndNewlines).prefix(1_000))
        let title = "Problem with \(earbuds)"
        let body = """
            **Earbuds:** \(earbuds)
            **Firmware:** \(firmware ?? "–")
            **App:** FlyEQ \(app)

            What happens, and with which device (iPhone, Mac, Android)?

            ```text
            \(said)
            ```

            What did you try already?

            """
        return IssueLink(url: makeURL(title: title, body: body), title: title, body: body, shortened: false)
    }

    static func makeURL(title: String, body: String) -> URL {
        URL(string: "\(newIssue.absoluteString)?title=\(encode(title))&body=\(encode(body))")!
    }

    private static let unreserved = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// Percent-encodes everything but the unreserved characters (RFC 3986), as UTF-8.
    public static func encode(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    private static func json(_ report: Diagnostics, pretty: Bool) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(report)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}
