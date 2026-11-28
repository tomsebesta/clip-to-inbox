import AppKit

public enum SaveResult: Equatable {
    public enum Kind: Equatable { case text, markdown, folder, image }
    public enum Nothing: Equatable { case empty, files(count: Int) }

    /// Written and read back identical. `characters` counts what a person sees
    /// as characters (grapheme clusters); 0 for an image. `notDownloaded`: web images
    /// that stayed https:// links (failed, too big, not an image, over a limit).
    case saved(url: URL, kind: Kind, characters: Int, images: Int, notDownloaded: Int)
    case nothing(Nothing)
    case failed(String)
}

public enum ClipWriter {
    /// Reads `pasteboard` and writes the result into `folder`.
    /// Blocks while web images download: call it off the main thread in an app.
    /// `header`: frontmatter with the source and the time (Add Source Header); nil = none.
    public static func save(from pasteboard: NSPasteboard, to folder: URL, date: Date = Date(),
                            fetcher: ImageFetching = WebImageFetcher(), header: SourceHeader? = nil) -> SaveResult {
        save(ClipReader.read(pasteboard), to: folder, date: date, fetcher: fetcher, header: header)
    }

    /// Writes `payload`. For `.webPage` it first downloads the images with `fetcher`
    /// (blocking); an image that fails stays a link and never stops the text from being saved.
    /// With a `header`, every Markdown file (not an image) starts with its frontmatter;
    /// without one the file is exactly the clipboard (text) or the converted Markdown.
    public static func save(_ payload: ClipPayload, to folder: URL, date: Date = Date(),
                            fetcher: ImageFetching = WebImageFetcher(), header: SourceHeader? = nil) -> SaveResult {
        switch payload {
        case .empty:
            return .nothing(.empty)
        case .files(let count):
            return .nothing(.files(count: count))
        default:
            break
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            return .failed("Folder not found: \(folder.path)")
        }
        var payload = payload
        var notDownloaded = 0
        if case .webPage(let html) = payload {
            let conversion = ClipReader.convertHTML(html, fetcher: fetcher)
            notDownloaded = conversion.remoteImages
            payload = conversion.images.isEmpty
                ? .markdown(conversion.markdown)
                : .bundle(markdown: conversion.markdown, images: conversion.images)
        }
        // After downloading, which can take a while: the name must be free now.
        let base = uniqueBaseName(in: folder, base: baseName(for: date))
        let top = Data((header?.frontmatter(saved: date) ?? "").utf8)

        do {
            switch payload {
            case .text(let data):
                let url = folder.appendingPathComponent(base + ".md")
                try writeNew(top + data, to: url)
                return .saved(url: url, kind: .text, characters: characterCount(data), images: 0, notDownloaded: 0)

            case .markdown(let md):
                let data = top + Data(md.utf8)
                let url = folder.appendingPathComponent(base + ".md")
                try writeNew(data, to: url)
                return .saved(url: url, kind: .markdown, characters: md.count, images: 0, notDownloaded: notDownloaded)

            case .bundle(let md, let images):
                let dir = folder.appendingPathComponent(base, isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
                do {
                    try writeNew(top + Data(md.utf8), to: dir.appendingPathComponent("text.md"))
                    for image in images {
                        try writeNew(image.data, to: dir.appendingPathComponent(image.fileName))
                    }
                } catch {
                    // Remove only what this attempt created: the folder is new (createDirectory
                    // fails if it already exists), so everything in it is ours.
                    try? FileManager.default.removeItem(at: dir)
                    throw error
                }
                return .saved(url: dir, kind: .folder, characters: md.count, images: images.count, notDownloaded: notDownloaded)

            case .image(let data):
                let url = folder.appendingPathComponent(base + ".png")
                try writeNew(data, to: url)
                return .saved(url: url, kind: .image, characters: 0, images: 1, notDownloaded: 0)

            case .empty, .files, .webPage:
                return .nothing(.empty) // handled above
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// "2026-01-31-142501" in local time.
    public static func baseName(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f.string(from: date)
    }

    /// First of base, base-2, base-3... for which no .md, .png or folder exists.
    public static func uniqueBaseName(in folder: URL, base: String) -> String {
        let fm = FileManager.default
        func taken(_ name: String) -> Bool {
            fm.fileExists(atPath: folder.appendingPathComponent(name + ".md").path)
                || fm.fileExists(atPath: folder.appendingPathComponent(name + ".png").path)
                || fm.fileExists(atPath: folder.appendingPathComponent(name).path)
        }
        if !taken(base) { return base }
        var n = 2
        while taken("\(base)-\(n)") { n += 1 }
        return "\(base)-\(n)"
    }

    public static func characterCount(_ data: Data) -> Int {
        String(decoding: data, as: UTF8.self).count
    }

    /// Writes without ever replacing an existing file, then reads the file back
    /// and compares it byte for byte.
    static func writeNew(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .withoutOverwriting)
        let back = try? Data(contentsOf: url)
        guard back == data else {
            try? FileManager.default.removeItem(at: url) // our own file, created just above
            throw NSError(domain: "ClipWriter", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Check failed: \(url.lastPathComponent) differs from the clipboard",
            ])
        }
    }
}
