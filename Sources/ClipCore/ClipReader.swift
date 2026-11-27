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
    /// Order: Finder files, HTML with local images, HTML with remote images,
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
            if !conversion.images.isEmpty {
                return .bundle(markdown: conversion.markdown, images: conversion.images)
            }
            if conversion.remoteImages > 0 {
                return .markdown(conversion.markdown)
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
        var remoteImages: Int
    }

    static func htmlString(_ pb: NSPasteboard) -> String? {
        if let s = pb.string(forType: .html), !s.isEmpty { return s }
        if let d = pb.data(forType: .html), !d.isEmpty { return String(decoding: d, as: UTF8.self) }
        return nil
    }

    static func convertHTML(_ html: String) -> HTMLConversion {
        var images: [ClipImage] = []
        var remote = 0
        let md = HTMLToMarkdown.convert(html) { src, _ in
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
            if lower.hasPrefix("https://") || lower.hasPrefix("http://") {
                remote += 1
                return src
            }
            if lower.hasPrefix("//") {
                remote += 1
                return "https:" + src
            }
            return nil // cid:, blob:, relative paths: nothing to point to
        }
        return HTMLConversion(markdown: md, images: images, remoteImages: remote)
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
