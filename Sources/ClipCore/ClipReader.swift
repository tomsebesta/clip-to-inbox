import AppKit
import UniformTypeIdentifiers

/// What the clipboard turns into.
public enum ClipPayload {
    /// Plain text, written byte for byte as <time>.md.
    case text(Data)
    /// Markdown converted from HTML that only has remote images (links stay links): <time>.md.
    case markdown(String)
    /// Text with local images: folder <time>/ with text.md and img-01.<ext>, img-02.<ext>...
    case bundle(markdown: String, images: [ClipImage])
    /// HTML with images on the web (and maybe local ones too). ClipWriter downloads them
    /// and then writes a bundle, or a plain .md when no image could be saved.
    case webPage(html: String)
    /// Only an image, no text: <time>.png.
    case image(Data)
    /// Files copied in Finder. Not supported yet.
    case files(count: Int)
    /// Nothing usable.
    case empty
}

public enum ClipReader {
    static let rtfdType = NSPasteboard.PasteboardType("com.apple.flat-rtfd")

    /// Decides what to save. Works with any pasteboard, not only the general one.
    ///
    /// Order: Finder files, HTML with images on the web, HTML with local images,
    /// RTFD with attachments (Notes), plain text, image.
    /// An image is saved only when there is no text: Word and Pages add a PNG
    /// preview next to the text, and that preview is ignored.
    public static func read(_ pb: NSPasteboard) -> ClipPayload {
        let types = pb.types ?? []
        if types.isEmpty { return .empty }

        if types.contains(.fileURL) {
            let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) ?? []
            return .files(count: max(urls.count, 1))
        }

        var htmlResult: HTMLConversion?
        if types.contains(.html), let html = htmlString(pb) {
            let conversion = convertHTML(html)
            htmlResult = conversion
            if conversion.remoteImages > 0 {
                return .webPage(html: html)
            }
            if !conversion.images.isEmpty {
                return .bundle(markdown: conversion.markdown, images: conversion.images)
            }
        }

        if types.contains(rtfdType), let data = pb.data(forType: rtfdType),
           let rtfd = convertRTFD(data), !rtfd.images.isEmpty {
            return .bundle(markdown: rtfd.markdown, images: rtfd.images)
        }

        if let text = pb.data(forType: .string), !text.isEmpty {
            return .text(text)
        }

        if let image = imageData(pb, types: types) {
            return .image(image)
        }

        // Rich text without a plain text version (rare).
        if let md = htmlResult?.markdown, !md.isEmpty {
            return .markdown(md)
        }
        if let data = pb.data(forType: .rtf),
           let s = NSAttributedString(rtf: data, documentAttributes: nil)?.string, !s.isEmpty {
            return .text(Data(s.utf8))
        }
        return .empty
    }

    // MARK: - HTML

    struct HTMLConversion {
        var markdown: String
        var images: [ClipImage]
        /// Images left as https:// links (not downloaded, or failed).
        var remoteImages: Int
    }

    static func htmlString(_ pb: NSPasteboard) -> String? {
        if let s = pb.string(forType: .html), !s.isEmpty { return s }
        if let d = pb.data(forType: .html), !d.isEmpty { return String(decoding: d, as: UTF8.self) }
        return nil
    }

    /// Web address of an <img src>, or nil when it isn't one. //host/... becomes https.
    static func remoteURL(_ src: String) -> URL? {
        let lower = src.lowercased()
        let full: String
        if lower.hasPrefix("https://") || lower.hasPrefix("http://") { full = src }
        else if lower.hasPrefix("//") { full = "https:" + src }
        else { return nil }
        return URL(string: full) ?? URL(string: full.replacingOccurrences(of: " ", with: "%20"))
    }

    /// Converts HTML to Markdown and collects its images in page order.
    /// Web images are downloaded with `fetcher` (all at once, before numbering);
    /// those that fail stay links. Without a fetcher nothing is downloaded.
    static func convertHTML(_ html: String, fetcher: ImageFetching? = nil) -> HTMLConversion {
        var downloaded: [URL: FetchedImage] = [:]
        if let fetcher {
            var wanted: [URL] = []
            var alternatives: [URL: [String]] = [:]
            _ = HTMLToMarkdown.convert(html, tags: { tag in
                if !Images.isPixel(width: tag.width, height: tag.height), let url = remoteURL(tag.src) {
                    wanted.append(url)
                    if !tag.srcset.isEmpty { alternatives[url, default: []] += tag.srcset }
                }
                return nil
            })
            if !wanted.isEmpty { downloaded = fetcher.fetch(wanted, alternatives: alternatives) }
        }

        var images: [ClipImage] = []
        var remote = 0
        var savedRemote: [URL: String] = [:] // the same picture twice on a page is saved once
        let md = HTMLToMarkdown.convert(html, tags: { tag in
            let src = tag.src
            let lower = src.lowercased()
            if lower.hasPrefix("data:") {
                guard let decoded = Images.decodeDataURI(src),
                      let prepared = Images.prepare(decoded.data, mimeType: decoded.mimeType)
                else { return nil }
                let name = Images.fileName(index: images.count + 1, ext: prepared.ext)
                images.append(ClipImage(fileName: name, data: prepared.data))
                return name
            }
            if lower.hasPrefix("file:") {
                // Word puts its images in a temporary folder and links them from the HTML.
                guard let url = URL(string: src), url.isFileURL,
                      let d = try? Data(contentsOf: url),
                      let prepared = Images.prepare(d)
                else { return nil }
                let name = Images.fileName(index: images.count + 1, ext: prepared.ext, original: url.lastPathComponent)
                images.append(ClipImage(fileName: name, data: prepared.data))
                return name
            }
            if let url = remoteURL(src) {
                // Tracking pixels (and spacers) carry nothing to read: never downloaded,
                // dropped from the text (alt text stays), so no Markdown viewer loads them later.
                if Images.isPixel(width: tag.width, height: tag.height) { return nil }
                if let name = savedRemote[url] { return name }
                guard let image = downloaded[url] else {
                    remote += 1
                    return lower.hasPrefix("//") ? "https:" + src : src
                }
                // Turned out to be a pixel after downloading: dropped the same way.
                if image.isPixel { return nil }
                let name = Images.fileName(index: images.count + 1, ext: image.ext, original: webFileName(url))
                images.append(ClipImage(fileName: name, data: image.data))
                savedRemote[url] = name
                return name
            }
            return nil // cid:, blob:, relative paths: nothing to point to
        })
        return HTMLConversion(markdown: md, images: images, remoteImages: remote)
    }

    /// Last part of the URL path, decoded; query and fragment are not part of it.
    /// Images.fileName sanitizes it (no slashes, no leading dots, 60 characters).
    static func webFileName(_ url: URL) -> String? {
        let last = url.lastPathComponent
        if last.isEmpty || last == "/" { return nil }
        return last.removingPercentEncoding ?? last
    }

    // MARK: - RTFD

    static func convertRTFD(_ data: Data) -> (markdown: String, images: [ClipImage])? {
        guard let attributed = NSAttributedString(rtfd: data, documentAttributes: nil) else { return nil }
        var images: [ClipImage] = []
        var out = ""
        let ns = attributed.string as NSString
        attributed.enumerateAttribute(.attachment, in: NSRange(location: 0, length: attributed.length)) { value, range, _ in
            guard let attachment = value as? NSTextAttachment else {
                out += ns.substring(with: range)
                return
            }
            if let prepared = attachmentImage(attachment) {
                let original = attachment.fileWrapper?.preferredFilename ?? attachment.fileWrapper?.filename
                let name = Images.fileName(index: images.count + 1, ext: prepared.ext, original: original)
                images.append(ClipImage(fileName: name, data: prepared.data))
                out += "![](\(name))"
            } else if let fileName = attachment.fileWrapper?.preferredFilename ?? attachment.fileWrapper?.filename {
                out += "[\(fileName)]"
            }
            // The attachment character (U+FFFC) itself is dropped.
            let rest = ns.substring(with: range).replacingOccurrences(of: "\u{FFFC}", with: "")
            out += rest
        }
        return (out.isEmpty ? "" : (out.hasSuffix("\n") ? out : out + "\n"), images)
    }

    static func attachmentImage(_ attachment: NSTextAttachment) -> (data: Data, ext: String)? {
        if let wrapper = attachment.fileWrapper, wrapper.isRegularFile, let d = wrapper.regularFileContents,
           let prepared = Images.prepare(d) {
            return prepared
        }
        if let d = attachment.contents, let prepared = Images.prepare(d) {
            return prepared
        }
        if let image = attachment.image, let tiff = image.tiffRepresentation, let png = Images.pngData(from: tiff) {
            return (png, "png")
        }
        return nil
    }

    // MARK: - Image

    static func imageData(_ pb: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Data? {
        if let png = pb.data(forType: .png), Images.sniffExtension(png) == "png" { return png }
        if let tiff = pb.data(forType: .tiff), let png = Images.pngData(from: tiff) { return png }
        for type in types {
            guard let ut = UTType(type.rawValue), ut.conforms(to: .image),
                  let d = pb.data(forType: type), let png = Images.pngData(from: d)
            else { continue }
            return png
        }
        return nil
    }
}
