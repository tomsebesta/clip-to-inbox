import Foundation

/// An image downloaded from the web, checked and ready to be written.
public struct FetchedImage: Equatable {
    public let data: Data
    /// Extension by the real format (magic bytes), never by the URL.
    public let ext: String

    public init(data: Data, ext: String) {
        self.data = data
        self.ext = ext
    }
}

/// Downloads images for HTML that only links them. Blocking: call it off the main thread
/// in the app. URLs that are missing from the result failed and stay links.
public protocol ImageFetching {
    func fetch(_ urls: [URL]) -> [URL: FetchedImage]
}

/// Never downloads anything: every remote image stays a link.
public struct NoImageFetching: ImageFetching {
    public init() {}
    public func fetch(_ urls: [URL]) -> [URL: FetchedImage] { [:] }
}

/// Downloads images over HTTPS with hard limits. Only GET, no cookies, no cache,
/// no credentials, nothing stored between saves.
public final class WebImageFetcher: ImageFetching {
    public struct Limits: Equatable {
        /// One image larger than this is not saved (bytes).
        public var maxImageBytes: Int = 20 * 1024 * 1024
        /// All images of one save together (bytes).
        public var maxTotalBytes: Int = 200 * 1024 * 1024
        /// Images downloaded per save; the rest stay links.
        public var maxImages: Int = 200
        /// One image, from start to the last byte (seconds).
        public var timeoutPerImage: TimeInterval = 20
        /// Whole save; what is not done by then stays a link (seconds).
        public var totalTimeout: TimeInterval = 60
        /// Downloads at the same time.
        public var maxConcurrent: Int = 6
        /// Redirects followed per image.
        public var maxRedirects: Int = 5
        /// Formats that are converted to PNG (HEIC, AVIF, TIFF...) are decoded only up to this size.
        public var maxPixels: Int = 100_000_000

        public init() {}
    }

    public let limits: Limits
    private let protocolClasses: [AnyClass]

    /// `protocolClasses` is for tests: a URLProtocol that answers instead of the network.
    public init(limits: Limits = Limits(), protocolClasses: [AnyClass] = []) {
        self.limits = limits
        self.protocolClasses = protocolClasses
    }

    /// The URL that is actually requested, or nil when it must not be.
    /// http:// is upgraded to https://, as browsers do with images on https pages.
    public static func requestURL(for url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              url.user == nil, url.password == nil,
              let host = url.host, !host.isEmpty, !isBlockedHost(host),
              url.absoluteString.utf8.count <= 4096
        else { return nil }
        if scheme == "https" { return url }
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        c.scheme = "https"
        if c.port == 80 { c.port = nil }
        return c.url
    }

    /// Hosts on this Mac or the local network: never contacted. A copied page must not
    /// make the app talk to the router, a printer or a local server.
    public static func isBlockedHost(_ rawHost: String) -> Bool {
        var host = rawHost.lowercased()
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("[") && host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local")
            || host.hasSuffix(".internal") || host.hasSuffix(".home.arpa") { return true }
        if host.contains(":") {
            // IPv6 literal: loopback, unspecified, link-local, unique local, IPv4-mapped.
            if host == "::1" || host == "::" || host.hasPrefix("fe80:") || host.hasPrefix("fc") || host.hasPrefix("fd")
                || host.hasPrefix("::ffff:") { return true }
            return false
        }
        // A host whose last label is a number is an IPv4 address to the network stack, and
        // inet_aton reads more than a.b.c.d: octal (012 = 10), hex (0x0a), 1 to 4 parts
        // (127.1, 2130706433). Only the plain form is judged by its range; every other
        // numeric spelling is blocked, so no notation trick can reach a local address.
        guard looksNumeric(host) else { return false }
        guard let ip = canonicalIPv4(host) else { return true }
        let (a, b) = (ip[0], ip[1])
        if a == 0 || a == 10 || a == 127 { return true }
        if a == 169 && b == 254 { return true }
        if a == 172 && (16...31).contains(b) { return true }
        if a == 192 && b == 168 { return true }
        if a == 100 && (64...127).contains(b) { return true } // carrier-grade NAT
        if a >= 224 { return true }                           // multicast, reserved, broadcast
        return false
    }

    /// True when the last label is a decimal, octal or hex number (how URL parsers spot IPv4).
    private static func looksNumeric(_ host: String) -> Bool {
        guard let last = host.split(separator: ".", omittingEmptySubsequences: false).last, !last.isEmpty else { return false }
        if last.hasPrefix("0x") { return last.dropFirst(2).allSatisfy { $0.isASCII && $0.isHexDigit } }
        return last.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// a.b.c.d with four decimal parts 0...255 and no leading zeros; nil for anything else.
    private static func canonicalIPv4(_ host: String) -> [Int]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var out: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.count <= 3, p.allSatisfy({ $0.isASCII && $0.isNumber }),
                  p == "0" || !p.hasPrefix("0"), let n = Int(p), n <= 255 else { return nil }
            out.append(n)
        }
        return out
    }

    public func fetch(_ urls: [URL]) -> [URL: FetchedImage] { [:] }
}

/// Downloads images over HTTPS with hard limits. Only GET, no cookies, no cache,
/// no credentials, nothing stored between saves.
public final class WebImageFetcher: ImageFetching {
    public struct Limits: Equatable {
        /// One image larger than this is not saved (bytes).
        public var maxImageBytes: Int = 20 * 1024 * 1024
        /// All images of one save together (bytes).
        public var maxTotalBytes: Int = 200 * 1024 * 1024
        /// Images downloaded per save; the rest stay links.
        public var maxImages: Int = 200
        /// One image, from start to the last byte (seconds).
        public var timeoutPerImage: TimeInterval = 20
        /// Whole save; what is not done by then stays a link (seconds).
        public var totalTimeout: TimeInterval = 60
        /// Downloads at the same time.
        public var maxConcurrent: Int = 6
        /// Redirects followed per image.
        public var maxRedirects: Int = 5
        /// Formats that are converted to PNG (HEIC, AVIF, TIFF...) are decoded only up to this size.
        public var maxPixels: Int = 100_000_000

        public init() {}
    }

    public let limits: Limits
    private let protocolClasses: [AnyClass]

    /// `protocolClasses` is for tests: a URLProtocol that answers instead of the network.
    public init(limits: Limits = Limits(), protocolClasses: [AnyClass] = []) {
        self.limits = limits
        self.protocolClasses = protocolClasses
    }

    /// The URL that is actually requested, or nil when it must not be.
    /// http:// is upgraded to https://, as browsers do with images on https pages.
    public static func requestURL(for url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              url.user == nil, url.password == nil,
              let host = url.host, !host.isEmpty, !isBlockedHost(host),
              url.absoluteString.utf8.count <= 4096
        else { return nil }
        if scheme == "https" { return url }
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        c.scheme = "https"
        if c.port == 80 { c.port = nil }
        return c.url
    }

    /// Hosts on this Mac or the local network: never contacted. A copied page must not
    /// make the app talk to the router, a printer or a local server.
    public static func isBlockedHost(_ rawHost: String) -> Bool {
        var host = rawHost.lowercased()
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("[") && host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local")
            || host.hasSuffix(".internal") || host.hasSuffix(".home.arpa") { return true }
        if host.contains(":") {
            // IPv6 literal: loopback, unspecified, link-local, unique local, IPv4-mapped.
            if host == "::1" || host == "::" || host.hasPrefix("fe80:") || host.hasPrefix("fc") || host.hasPrefix("fd")
                || host.hasPrefix("::ffff:") { return true }
            return false
        }
        if let ip = ipv4(host) {
            let (a, b) = (ip[0], ip[1])
            if a == 0 || a == 10 || a == 127 { return true }
            if a == 169 && b == 254 { return true }
            if a == 172 && (16...31).contains(b) { return true }
            if a == 192 && b == 168 { return true }
            if a == 100 && (64...127).contains(b) { return true } // carrier-grade NAT
            if a >= 224 { return true }                           // multicast, reserved, broadcast
            return false
        }
        // Numbers only (e.g. 2130706433, 0x7f000001) are IPv4 in disguise.
        if host.allSatisfy({ $0.isHexDigit || $0 == "." || $0 == "x" }) && host.first?.isNumber == true { return true }
        return false
    }

    private static func ipv4(_ host: String) -> [Int]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var out: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.count <= 3, p.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(p), n <= 255 else { return nil }
            out.append(n)
        }
        return out
    }

    public func fetch(_ urls: [URL]) -> [URL: FetchedImage] {
        // Unique, allowed, at most maxImages; keep the page order.
        var jobs: [(original: URL, request: URL)] = []
        var seen = Set<URL>()
        for url in urls where !seen.contains(url) {
            seen.insert(url)
            guard jobs.count < limits.maxImages, let request = Self.requestURL(for: url) else { continue }
            jobs.append((url, request))
        }
        if jobs.isEmpty { return [:] }

        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = limits.timeoutPerImage
        config.timeoutIntervalForResource = limits.timeoutPerImage
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = limits.maxConcurrent
        // No AVIF: most Markdown viewers can't show it. WebP, PNG, JPEG and GIF are kept as they are.
        config.httpAdditionalHeaders = ["Accept": "image/webp,image/png,image/jpeg,image/gif,image/svg+xml;q=0.9,image/*;q=0.8,*/*;q=0.5"]
        if !protocolClasses.isEmpty { config.protocolClasses = protocolClasses }

        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let batch = Batch(jobs: jobs, limits: limits)
        let session = URLSession(configuration: config, delegate: batch, delegateQueue: queue)
        queue.addOperation { batch.start(session) }
        _ = batch.done.wait(timeout: .now() + limits.totalTimeout)
        var results: [URL: FetchedImage] = [:]
        queue.addOperations([BlockOperation { results = batch.finish() }], waitUntilFinished: true)
        session.invalidateAndCancel()
        return results
    }
}

/// State of one fetch() call. Touched only on the session's serial delegate queue.
private final class Batch: NSObject, URLSessionDataDelegate {
    let jobs: [(original: URL, request: URL)]
    let limits: WebImageFetcher.Limits
    let done = DispatchSemaphore(value: 0)

    private var next = 0
    private var running = 0
    private var finished = false
    private var totalBytes = 0
    private var buffers: [Int: Data] = [:]        // task id -> bytes so far
    private var jobOf: [Int: Int] = [:]           // task id -> index in jobs
    private var mimeOf: [Int: String] = [:]
    private var redirects: [Int: Int] = [:]
    private var rejected = Set<Int>()
    private var results: [URL: FetchedImage] = [:]

    init(jobs: [(original: URL, request: URL)], limits: WebImageFetcher.Limits) {
        self.jobs = jobs
        self.limits = limits
    }

    func start(_ session: URLSession) {
        while running < limits.maxConcurrent && next < jobs.count { launch(session) }
    }

    private func launch(_ session: URLSession) {
        var request = URLRequest(url: jobs[next].request)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        let task = session.dataTask(with: request)
        jobOf[task.taskIdentifier] = next
        next += 1
        running += 1
        // Own deadline as well: it holds even when the server trickles bytes.
        let timeout = limits.timeoutPerImage
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak task] in task?.cancel() }
        task.resume()
    }

    /// Called once, after done fired or the total timeout passed.
    func finish() -> [URL: FetchedImage] {
        finished = true
        return results
    }

    private func reject(_ task: URLSessionTask) {
        rejected.insert(task.taskIdentifier)
        buffers[task.taskIdentifier] = nil
        task.cancel()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard !finished, let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            rejected.insert(dataTask.taskIdentifier)
            return completionHandler(.cancel)
        }
        let mime = (http.mimeType ?? "").lowercased()
        // A web page, JSON or a script is not an image. Unknown or octet-stream: decided by the bytes.
        if !mime.isEmpty && !mime.hasPrefix("image/") && mime != "application/octet-stream" && mime != "binary/octet-stream" {
            rejected.insert(dataTask.taskIdentifier)
            return completionHandler(.cancel)
        }
        if http.expectedContentLength > Int64(limits.maxImageBytes)
            || totalBytes + Int(max(http.expectedContentLength, 0)) > limits.maxTotalBytes {
            rejected.insert(dataTask.taskIdentifier)
            return completionHandler(.cancel)
        }
        mimeOf[dataTask.taskIdentifier] = mime
        buffers[dataTask.taskIdentifier] = Data()
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let id = dataTask.taskIdentifier
        guard !finished, !rejected.contains(id), var buffer = buffers[id] else { return }
        totalBytes += data.count
        if buffer.count + data.count > limits.maxImageBytes || totalBytes > limits.maxTotalBytes {
            return reject(dataTask)
        }
        buffer.append(data)
        buffers[id] = buffer
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let id = task.taskIdentifier
        let count = (redirects[id] ?? 0) + 1
        redirects[id] = count
        guard count <= limits.maxRedirects, let url = request.url, let allowed = WebImageFetcher.requestURL(for: url) else {
            rejected.insert(id)
            return completionHandler(nil)
        }
        var next = request
        next.url = allowed
        next.httpMethod = "GET"
        next.httpBody = nil
        next.httpShouldHandleCookies = false
        completionHandler(next)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        // Normal TLS check; never answer a login prompt.
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            completionHandler(.performDefaultHandling, nil)
        } else {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let id = task.taskIdentifier
        defer {
            buffers[id] = nil
            running -= 1
            if !finished {
                if next < jobs.count { start(session) }
                if running == 0 && next >= jobs.count { done.signal() }
            }
        }
        guard !finished, error == nil, !rejected.contains(id), let index = jobOf[id], let data = buffers[id],
              let status = (task.response as? HTTPURLResponse)?.statusCode, (200...299).contains(status),
              let image = Images.prepareDownloaded(data, mimeType: mimeOf[id], maxPixels: limits.maxPixels)
        else { return }
        results[jobs[index].original] = FetchedImage(data: image.data, ext: image.ext)
    }
}
