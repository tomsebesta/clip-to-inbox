import AppKit

/// Settings stored in UserDefaults, under the app's bundle ID. All can be set from the
/// command line: defaults write <bundle id> <key> <value>
public struct ClipPreferences {
    /// Download images that are only online (`https://`). Default on.
    /// Off: they stay links and the app makes no network request at all.
    public static let downloadImagesKey = "downloadImages"

    /// Start every Markdown file with a frontmatter: source address and time of saving.
    /// Default off: the file is then exactly the clipboard.
    public static let sourceHeaderKey = "sourceHeader"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var downloadImages: Bool {
        get { defaults.object(forKey: Self.downloadImagesKey) == nil ? true : defaults.bool(forKey: Self.downloadImagesKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.downloadImagesKey) }
    }

    public var sourceHeader: Bool {
        get { defaults.bool(forKey: Self.sourceHeaderKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.sourceHeaderKey) }
    }

    /// The header for one save, read from `pasteboard`; nil when the switch is off.
    public func header(for pasteboard: NSPasteboard) -> SourceHeader? {
        sourceHeader ? SourceHeader(pasteboard: pasteboard) : nil
    }

    /// The fetcher for one save: `web` when downloading is on, otherwise one that never connects.
    public func imageFetcher(web: @autoclosure () -> ImageFetching = WebImageFetcher()) -> ImageFetching {
        downloadImages ? web() : NoImageFetching()
    }
}
