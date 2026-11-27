import Foundation
import ImageIO
import UniformTypeIdentifiers

/// An image that goes next to text.md, e.g. img-01.png.
public struct ClipImage: Equatable {
    public let fileName: String
    public let data: Data

    public init(fileName: String, data: Data) {
        self.fileName = fileName
        self.data = data
    }
}

public enum Images {
    /// File extension for formats every Markdown viewer and AI reads as-is.
    /// Anything else (TIFF, HEIC, BMP...) is converted to PNG.
    static func sniffExtension(_ d: Data) -> String? {
        let b = [UInt8](d.prefix(12))
        if b.count >= 8, b[0] == 0x89, b[1] == 0x50, b[2] == 0x4E, b[3] == 0x47 { return "png" }
        if b.count >= 3, b[0] == 0xFF, b[1] == 0xD8, b[2] == 0xFF { return "jpg" }
        if b.count >= 4, b[0] == 0x47, b[1] == 0x49, b[2] == 0x46, b[3] == 0x38 { return "gif" }
        if b.count >= 12, b[0] == 0x52, b[1] == 0x49, b[2] == 0x46, b[3] == 0x46,
           b[8] == 0x57, b[9] == 0x45, b[10] == 0x42, b[11] == 0x50 { return "webp" }
        return nil
    }

    /// Re-encodes any image format ImageIO can read as PNG.
    static func pngData(from d: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(d as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    /// Image bytes ready to be written, with the right extension. Nil if not an image.
    static func prepare(_ d: Data, mimeType: String? = nil) -> (data: Data, ext: String)? {
        if let ext = sniffExtension(d) { return (d, ext) }
        if mimeType == "image/svg+xml" { return (d, "svg") }
        if let png = pngData(from: d) { return (png, "png") }
        return nil
    }

    /// Largest side of a tracking pixel or spacer, in px.
    public static let pixelMaxSide: Double = 2

    /// Size given in HTML says tracking pixel: at least one side given and every given side
    /// at most 2 px. Without a size in HTML it's not a pixel (decided after download).
    public static func isPixel(width: Double?, height: Double?) -> Bool {
        let sides = [width, height].compactMap { $0 }
        return !sides.isEmpty && sides.allSatisfy { $0 <= pixelMaxSide }
    }

    /// Real size from the image header, without decoding it. Nil for SVG and unreadable data.
    static func pixelSize(_ d: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(d as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return (w, h)
    }

    /// Bytes from the web: accepted only when they really are an image.
    /// Known formats by magic bytes; SVG only when the server says so and it starts like SVG;
    /// other formats ImageIO reads (HEIC, AVIF, TIFF...) become PNG, up to `maxPixels`.
    static func prepareDownloaded(_ d: Data, mimeType: String?, maxPixels: Int) -> (data: Data, ext: String)? {
        if d.isEmpty { return nil }
        if let ext = sniffExtension(d) { return (d, ext) }
        if mimeType == "image/svg+xml" {
            let head = String(decoding: d.prefix(1024), as: UTF8.self).lowercased()
            return head.contains("<svg") ? (d, "svg") : nil
        }
        guard let source = CGImageSourceCreateWithData(d as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= maxPixels / h
        else { return nil }
        guard let png = pngData(from: d) else { return nil }
        return (png, "png")
    }

    /// Decodes a data: URI. Returns the bytes and the MIME type.
    static func decodeDataURI(_ uri: String) -> (data: Data, mimeType: String)? {
        guard uri.lowercased().hasPrefix("data:"), let comma = uri.firstIndex(of: ",") else { return nil }
        let meta = uri[uri.index(uri.startIndex, offsetBy: 5)..<comma]
        let payload = String(uri[uri.index(after: comma)...])
        let parts = meta.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let mime: String = parts.first ?? ""
        if parts.contains("base64") {
            let cleaned = payload.filter { !$0.isWhitespace }
            let unescaped = cleaned.removingPercentEncoding ?? cleaned
            guard let d = Data(base64Encoded: unescaped, options: .ignoreUnknownCharacters) else { return nil }
            return (d, mime)
        }
        guard let text = payload.removingPercentEncoding else { return nil }
        return (Data(text.utf8), mime)
    }

    /// img-01.png, or img-01-<original-name>.png when the original name is meaningful.
    public static func fileName(index: Int, ext: String, original: String? = nil) -> String {
        let number = String(format: "img-%02d", index)
        if let original, let stem = cleanStem(original) { return "\(number)-\(stem).\(ext)" }
        return "\(number).\(ext)"
    }

    /// Meaningful part of an original file name, sanitized. Nil if the name says nothing.
    static func cleanStem(_ original: String) -> String? {
        var stem = original.trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = (stem as NSString).pathExtension
        if (1...5).contains(ext.count), ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
            stem = (stem as NSString).deletingPathExtension
        }
        stem = stem.trimmingCharacters(in: .whitespacesAndNewlines)
        if stem.isEmpty || isNonsenseName(stem) { return nil }
        let forbidden = Set("/:\\?*\"<>|()[]#%")
        var out = ""
        for ch in stem {
            if forbidden.contains(ch) { continue }
            if ch.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }) { continue }
            out.append(ch.isWhitespace ? "-" : ch)
        }
        while out.contains("--") { out = out.replacingOccurrences(of: "--", with: "-") }
        out = out.trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        if out.count > 60 { out = String(out.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: "-.")) }
        return out.isEmpty ? nil : out
    }

    /// Names that carry no information: Word clip_image001, image2, Pasted Graphic 3, numbers, UUIDs, hashes.
    static func isNonsenseName(_ stem: String) -> Bool {
        let patterns = [#"^clip_image\d+$"#, #"^image\d*$"#, #"^pasted graphic( \d+)?$"#, #"^[\d\s._-]+$"#,
                        // CDN names: a hash with the size behind it, e.g. 3f9a...e1-1200x800
                        #"^[0-9a-f]{16,}[-_]\d+x\d+$"#]
        for p in patterns where stem.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        let compact = stem.filter { $0 != "-" && $0 != "_" && !$0.isWhitespace }
        if compact.count >= 16, compact.allSatisfy({ $0.isHexDigit }) { return true }
        return false
    }
}
