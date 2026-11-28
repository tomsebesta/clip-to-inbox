import AppKit

/// YAML frontmatter at the top of a saved Markdown file: where the clip came from and when.
///
///     ---
///     source: "https://example.com/article"
///     saved: "2026-11-28T19:35:00+01:00"
///     ---
///
/// Only the source is taken from the clipboard. Browsers don't put the page title there
/// (Chrome has no title type, Safari's archive of a selection has no <title>), so there is none.
public struct SourceHeader: Equatable {
    /// Address of the page, or nil when the clipboard doesn't say (Word, Notes, a chat app).
    public var source: String?

    public init(source: String?) {
        self.source = source
    }

    /// Reads the source from `pb`: Chrome's `org.chromium.source-url`, otherwise the main
    /// resource of Safari's web archive. Only http(s) and file addresses count; internal
    /// addresses of mail clients and editors (`about:`, `applewebdata:`...) are not a source.
    public init(pasteboard pb: NSPasteboard) {
        self.source = Self.sourceURL(pb)
    }

    static let chromeSourceType = NSPasteboard.PasteboardType("org.chromium.source-url")

    static func sourceURL(_ pb: NSPasteboard) -> String? {
        let types = pb.types ?? []
        if types.contains(chromeSourceType), let s = usable(pb.string(forType: chromeSourceType)) { return s }
        if types.contains(WebArchive.pasteboardType), let archive = WebArchive(pasteboard: pb),
           let s = usable(archive.mainURL) { return s }
        return nil
    }

    static func usable(_ raw: String?) -> String? {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty,
              let colon = s.firstIndex(of: ":")
        else { return nil }
        let scheme = s[..<colon].lowercased()
        return ["http", "https", "file"].contains(scheme) ? s : nil
    }

    /// The frontmatter block, ending with an empty line before the text.
    public func frontmatter(saved: Date, timeZone: TimeZone = .current) -> String {
        var out = "---\n"
        if let source { out += "source: \(Self.yamlQuoted(source))\n" }
        out += "saved: \(Self.yamlQuoted(Self.timestamp(saved, timeZone: timeZone)))\n"
        out += "---\n\n"
        return out
    }

    /// ISO 8601 with the local offset: 2026-11-28T19:35:00+01:00.
    public static func timestamp(_ date: Date, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssxxxxx"
        return f.string(from: date)
    }

    /// A YAML double-quoted scalar. Backslash and quote are escaped, control characters and
    /// line breaks become escapes, so a value can never end the string or the block.
    static func yamlQuoted(_ s: String) -> String {
        var out = "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{85}": out += "\\N"
            case "\u{2028}": out += "\\L"
            case "\u{2029}": out += "\\P"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F || (0x80..<0xA0).contains(scalar.value)
                    || scalar.value == 0xFEFF {
                    out += String(format: "\\u%04X", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }
}
