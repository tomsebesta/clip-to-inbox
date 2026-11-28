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
    /// With a Safari `archive` on the clipboard, its images are used first and only the rest
    /// is downloaded. Off means no web images at all, not even from the archive.
    public func imageFetcher(web: @autoclosure () -> ImageFetching = WebImageFetcher(),
                             archive: WebArchive? = nil) -> ImageFetching {
        guard downloadImages else { return NoImageFetching() }
        if let archive, !archive.resources.isEmpty { return ArchiveImageFetcher(archive: archive, web: web()) }
        return web()
    }

    /// Same, with the archive read from `pasteboard` (only when downloading is on).
    public func imageFetcher(for pasteboard: NSPasteboard,
                             web: @autoclosure () -> ImageFetching = WebImageFetcher()) -> ImageFetching {
        imageFetcher(web: web(), archive: downloadImages ? WebArchive(pasteboard: pasteboard) : nil)
    }
}
