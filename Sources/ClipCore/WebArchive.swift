import AppKit

/// Safari's copy of a selection (`com.apple.webarchive`): a property list with the HTML as
/// `WebMainResource` and every image of the selection as a `WebSubresources` entry,
/// each with `WebResourceURL`, `WebResourceMIMEType` and `WebResourceData`.
public struct WebArchive {
    public static let pasteboardType = NSPasteboard.PasteboardType("com.apple.webarchive")

    public struct Resource: Equatable {
        public let url: String
        public let mimeType: String?
        public let data: Data
    }

    /// Address of the page the selection was copied from.
    public let mainURL: String?
    /// Subresources in archive order, including those of frames.
    public let resources: [Resource]
    private let byKey: [String: Int]

    public init?(pasteboard pb: NSPasteboard) {
        guard let data = pb.data(forType: Self.pasteboardType) else { return nil }
        self.init(data: data)
    }

    public init?(data: Data) {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        let main = plist["WebMainResource"] as? [String: Any]
        mainURL = main?["WebResourceURL"] as? String
        var list: [Resource] = []
        Self.collect(plist, into: &list, depth: 0)
        resources = list
        var keys: [String: Int] = [:]
        for (i, r) in list.enumerated() {
            guard let url = URL(string: r.url), let key = Self.key(url) else { continue }
            if keys[key] == nil { keys[key] = i }
        }
        byKey = keys
    }

    private static func collect(_ archive: [String: Any], into list: inout [Resource], depth: Int) {
        for item in archive["WebSubresources"] as? [[String: Any]] ?? [] {
            guard let url = item["WebResourceURL"] as? String, let data = item["WebResourceData"] as? Data else { continue }
            list.append(Resource(url: url, mimeType: (item["WebResourceMIMEType"] as? String)?.lowercased(), data: data))
        }
        guard depth < 8 else { return }
        for frame in archive["WebSubframeArchives"] as? [[String: Any]] ?? [] {
            collect(frame, into: &list, depth: depth + 1)
        }
    }

    /// The archived copy of the image at `url`, if the archive has it.
    public func resource(for url: URL) -> Resource? {
        guard let key = Self.key(url), let i = byKey[key] else { return nil }
        return resources[i]
    }

    /// Lookup key: host and port, path and query with percent escapes decoded. The scheme
    /// is left out (`//host/a.png` in the HTML becomes https, the archive may say http),
    /// and so is the fragment, which is never sent to a server.
    static func key(_ url: URL) -> String? {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: true), let host = c.host?.lowercased(), !host.isEmpty
        else { return nil }
        let scheme = c.scheme?.lowercased()
        var port = ""
        if let p = c.port, !(p == 443 && scheme == "https"), !(p == 80 && scheme == "http") { port = ":\(p)" }
        let path = c.percentEncodedPath.removingPercentEncoding ?? c.percentEncodedPath
        var key = host + port + (path.isEmpty ? "/" : path)
        if let q = c.percentEncodedQuery { key += "?" + (q.removingPercentEncoding ?? q) }
        return key
    }
}

/// Takes web images from Safari's archive on the clipboard instead of downloading them:
/// the browser already has them, so no request is made for those. Images the archive
/// doesn't have (or whose bytes aren't an image) go to `web` as before.
/// The same limits apply to both together: count, bytes per image and per save,
/// image check, tracking pixels.
public struct ArchiveImageFetcher: ImageFetching {
    public let archive: WebArchive
    public let web: ImageFetching
    public let limits: WebImageFetcher.Limits

    public init(archive: WebArchive, web: ImageFetching) {
        self.archive = archive
        self.web = web
        self.limits = (web as? WebImageFetcher)?.limits ?? WebImageFetcher.Limits()
    }

    public func fetch(_ urls: [URL]) -> [URL: FetchedImage] {
        fetch(urls, alternatives: [:])
    }

    /// `alternatives`: srcset addresses per src. Safari archives the picture it showed,
    /// on a Retina screen usually the 2x one; when several are in the archive, the largest wins.
    /// Relative srcset addresses are read against the page address.
    public func fetch(_ urls: [URL], alternatives: [URL: [String]]) -> [URL: FetchedImage] {
        var results: [URL: FetchedImage] = [:]
        var missing: [URL] = []
        var seen = Set<URL>()
        var taken = 0
        var bytes = 0
        let page = archive.mainURL.flatMap(URL.init(string:))
        for url in urls where !seen.contains(url) {
            seen.insert(url)
            guard taken < limits.maxImages else { continue }
            var candidates = [url]
            for raw in alternatives[url] ?? [] {
                let s = raw.hasPrefix("//") ? "https:" + raw : raw
                if let u = URL(string: s, relativeTo: page ?? url)?.absoluteURL { candidates.append(u) }
            }
            var best: FetchedImage?
            for candidate in candidates {
                guard let resource = archive.resource(for: candidate),
                      resource.data.count <= limits.maxImageBytes, bytes + resource.data.count <= limits.maxTotalBytes,
                      let image = FetchedImage.check(resource.data, mimeType: resource.mimeType, maxPixels: limits.maxPixels)
                else { continue }
                // A real picture beats a pixel; between pictures the larger one.
                if let b = best, !b.isPixel, image.isPixel || image.data.count <= b.data.count { continue }
                best = image
            }
            if let best {
                results[url] = best
                taken += 1
                bytes += best.data.count
            } else {
                missing.append(url)
            }
        }
        guard !missing.isEmpty, taken < limits.maxImages, bytes < limits.maxTotalBytes else { return results }
        let rest: ImageFetching
        if let fetcher = web as? WebImageFetcher {
            var left = fetcher.limits
            left.maxImages -= taken
            left.maxTotalBytes -= bytes
            rest = fetcher.with(limits: left)
        } else {
            rest = web
        }
        for (url, image) in rest.fetch(missing) { results[url] = image }
        return results
    }
}
