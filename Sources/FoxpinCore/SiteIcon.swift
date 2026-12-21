import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A site icon, always tied to the exact origin selected by the caller.
/// Neither the initializer nor the cache lookup makes a network request.
package struct SiteIcon: Sendable {
    private static let limit = 256 * 1024
    private let root: URL
    private let name: String
    let url: URL

    package init?(origin: String, root: URL) {
        let address = origin + "/favicon.ico"
        guard Privacy.origin(origin) == origin, origin.hasPrefix("https://") || Privacy.isLocal(origin),
            let url = URL(string: address), url.absoluteString == address, Privacy.origin(address) == origin,
            url.host?.isEmpty == false, url.user == nil, url.password == nil, url.path == "/favicon.ico",
            url.query == nil, url.fragment == nil, url.port.map({ (1...65535).contains($0) }) ?? true
        else { return nil }
        self.url = url
        self.root = root
        name = Data(origin.utf8).digest + ".png"
    }

    private func cache(create: Bool = false) throws -> SafeDirectory {
        if create { try ArchiveStore.ensurePrivate(root) }
        let home = try SafeDirectory(root)
        if create && mkdirat(home.descriptor, "site-icons", 0o700) != 0 && errno != EEXIST {
            throw ArchiveError.invalid
        }
        let folder = try home.directory("site-icons")
        var info = stat()
        guard fstat(folder.descriptor, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o077 == 0 else {
            throw ArchiveError.invalid
        }
        return folder
    }

    package func cached() -> Data? {
        guard let data = try? cache().data(name, limit: 32 * 1024),
            let (w, h) = ArchiveReader.pngSize(data), w <= 64, h <= 64
        else { return nil }
        return data
    }

    package func remove() {
        guard let folder = try? cache() else { return }
        _ = unlinkat(folder.descriptor, name, 0)
    }

    package func save(_ data: Data) throws {
        guard data.count <= 32 * 1024, let (w, h) = ArchiveReader.pngSize(data), w <= 64, h <= 64 else {
            throw ArchiveError.invalid
        }
        let folder = try cache(create: true)
        try ArchiveStore.writePrivate(data, to: folder.url.appendingPathComponent(name))
    }

    package var address: String { url.absoluteString }

    package func download() async throws -> Data {
        try await fetch(configuration: Self.configuration())
    }

    static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForResource = 6
        config.timeoutIntervalForRequest = 4
        return config
    }

    func fetch(configuration: URLSessionConfiguration) async throws -> Data {
        try Task.checkCancellation()
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        request.setValue("image/x-icon,image/vnd.microsoft.icon,image/png", forHTTPHeaderField: "Accept")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let policy = IconRequestPolicy()
        let session = URLSession(configuration: configuration, delegate: policy, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request, delegate: policy)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url,
            http.expectedContentLength <= Self.limit,
            http.value(forHTTPHeaderField: "Content-Range") == nil,
            (http.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() == "identity"
        else { throw ArchiveError.unavailable }
        let length: Int?
        if let header = http.value(forHTTPHeaderField: "Content-Length") {
            guard let count = Int(header), (1...Self.limit).contains(count) else { throw ArchiveError.invalid }
            length = count
        } else {
            length = nil
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < (length ?? Self.limit) else { throw ArchiveError.invalid }
            data.append(byte)
        }
        try Task.checkCancellation()
        if let length, data.count != length { throw ArchiveError.invalid }
        return try Self.thumbnail(data)
    }

    /// Reject active formats, animated PNGs and oversized icon frames. Draw on a fresh
    /// surface before encoding to avoid persisting metadata or the original response.
    static func thumbnail(_ data: Data) throws -> Data {
        let png = data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10])
        guard data.count <= limit, png || data.starts(with: [0, 0, 1, 0]),
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetType(source) as String? == (png ? UTType.png.identifier : UTType.ico.identifier),
            CGImageSourceGetStatus(source) == .statusComplete
        else { throw ArchiveError.invalid }
        let count = CGImageSourceGetCount(source)
        guard (1...(png ? 1 : 32)).contains(count) else { throw ArchiveError.invalid }
        var best = 0
        var distance = Int.max
        for index in 0..<count {
            guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
                (1...512).contains(w), (1...512).contains(h)
            else { throw ArchiveError.invalid }
            if abs(64 - max(w, h)) < distance {
                best = index
                distance = abs(64 - max(w, h))
            }
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
        ]
        guard let frame = CGImageSourceCreateThumbnailAtIndex(source, best, options as CFDictionary),
            frame.width <= 64, frame.height <= 64,
            let surface = CGContext(
                data: nil, width: frame.width, height: frame.height,
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw ArchiveError.invalid }
        surface.draw(frame, in: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
        let result = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(result, UTType.png.identifier as CFString, 1, nil),
            let pixelImage = surface.makeImage()
        else { throw ArchiveError.invalid }
        CGImageDestinationAddImage(output, pixelImage, nil)
        guard CGImageDestinationFinalize(output) else { throw ArchiveError.invalid }
        return result as Data
    }
}

final class IconRequestPolicy: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        urlSession(session, didReceive: challenge, completionHandler: completionHandler)
    }

    // TLS client certificates and some other challenges arrive at session level.
    // Never supply a credential or start an authentication retry.
    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let trust =
            challenge.previousFailureCount == 0
            && challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(trust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
}
