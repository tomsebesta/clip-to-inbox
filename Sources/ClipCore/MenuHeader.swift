import Foundation

/// The top of the menu: app name, tagline and "by <author>". The values come from
/// Info.plist, which build.sh writes from config.env.
public struct MenuHeader: Equatable {
    public let name: String
    public let tagline: String?
    /// Shown as "by <author>"; nil hides the line.
    public let author: String?
    /// Opened when the author line is clicked. Only http(s).
    public let authorURL: URL?

    public init(info: [String: Any], fallbackName: String) {
        func value(_ key: String) -> String? {
            let v = (info[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (v?.isEmpty == false) ? v : nil
        }
        name = value("CFBundleDisplayName") ?? value("CFBundleName") ?? fallbackName
        tagline = value("AppTagline")
        author = value("AppAuthor")
        if let raw = value("AppAuthorURL"), let url = URL(string: raw),
           let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http", url.host != nil {
            authorURL = url
        } else {
            authorURL = nil
        }
    }

    public var authorLine: String? { author.map { "by " + $0 } }
}
