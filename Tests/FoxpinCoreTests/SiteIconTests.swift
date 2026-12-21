import Foundation
import Testing
import os

@testable import FoxpinCore

private final class IconFixtureProtocol: URLProtocol, @unchecked Sendable {
    private static let calls = OSAllocatedUnfairLock(initialState: [URL: Int]())
    static func count(_ url: URL) -> Int { calls.withLock { $0[url] ?? 0 } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let attempt = Self.calls.withLock {
            $0[url, default: 0] += 1
            return $0[url]!
        }
        guard url.path == "/favicon.ico", url.port == 8452, url.query == nil,
            request.httpMethod == "GET", !request.httpShouldHandleCookies,
            ["Authorization", "Proxy-Authorization", "Cookie", "Referer", "Origin"].allSatisfy({
                request.value(forHTTPHeaderField: $0) == nil
            }), attempt == 1 || url.host == "cookies.invalid"
        else {
            client?.urlProtocol(self, didFailWithError: ArchiveError.invalid)
            return
        }
        var status = 200
        var location = url
        var headers = [String: String]()
        var data = Acceptance.png(128, 128)
        switch url.host {
        case "redirect.invalid", "loop.invalid":
            status = url.host == "loop.invalid" ? 308 : 302
            headers["Location"] = status == 308 ? url.absoluteString : "https://other.invalid:8452/favicon.ico"
        case "cookies.invalid":
            headers["Set-Cookie"] = "unexpected=1; Path=/; Secure"
            headers["Content-Length"] = String(data.count)
        case "large.invalid": data.append(Data(repeating: 1, count: 262145))
        case "range.invalid": headers["Content-Range"] = "bytes 0-127/400"
        case "compressed.invalid": headers["Content-Encoding"] = "gzip"
        case "long.invalid": headers["Content-Length"] = String(data.count - 1)
        case "short.invalid": headers["Content-Length"] = String(data.count + 1)
        case "huge.invalid": headers["Content-Length"] = "262145"
        case "empty.invalid": data = Data()
        case "html.invalid": data = Data("<html>login</html>".utf8)
        case "busy.invalid":
            status = 429
            headers["Retry-After"] = "0"
        case "login.invalid": status = 401
        case "unavailable.invalid": status = 503
        case "offline.invalid":
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        case "mismatch.invalid": location = URL(string: "https://other.invalid:8452/favicon.ico")!
        default: break
        }
        let response = HTTPURLResponse(
            url: location, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class IconChallengeSender: NSObject, URLAuthenticationChallengeSender {
    func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
    func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
    func cancel(_ challenge: URLAuthenticationChallenge) {}
}

struct SiteIconTests {
    @Test func originAndCookiePolicy() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        for invalid in [
            "file:///tmp/sample", "https://safe.test/path", "https://user:pass@safe.test",
            "https://safe.test?q=1", "https://safe.test#section", "http://intranet.local", "http://localhost.test",
            "https://safe.test:0", "https://safe.test:65536", "https://safe.test@other.test",
            "https://safe.test\\@other.test", "https://safe.test/../other", "https://safe.test//other.test",
        ] {
            #expect(SiteIcon(origin: invalid, root: home) == nil)
        }
        #expect(SiteIcon(origin: "http://localhost:3000", root: home)?.address == "http://localhost:3000/favicon.ico")
        let icon = try #require(SiteIcon(origin: "https://sample.invalid:8452", root: home))
        #expect(icon.address == "https://sample.invalid:8452/favicon.ico")
        #expect(icon.cached() == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.path).isEmpty)
        let config = SiteIcon.configuration()
        #expect(config.httpCookieStorage == nil && config.urlCache == nil && config.urlCredentialStorage == nil)
        #expect(!config.httpShouldSetCookies)
        config.protocolClasses = [IconFixtureProtocol.self]
        let image = try await icon.fetch(configuration: config)
        #expect(ArchiveReader.pngSize(image)?.0 == 64)
        #expect(icon.cached() == nil)
        let cookies = try #require(SiteIcon(origin: "https://cookies.invalid:8452", root: home))
        _ = try await cookies.fetch(configuration: config)
        _ = try await cookies.fetch(configuration: config)
        #expect(IconFixtureProtocol.count(cookies.url) == 2)
    }

    @Test func rejectsUnexpectedResponsesWithoutRetryOrCacheWrites() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let config = SiteIcon.configuration()
        config.protocolClasses = [IconFixtureProtocol.self]
        for host in [
            "large", "redirect", "loop", "range", "compressed", "long", "short", "huge", "empty",
            "html", "busy", "login", "unavailable", "offline", "mismatch",
        ] {
            let item = try #require(SiteIcon(origin: "https://\(host).invalid:8452", root: home))
            await #expect(throws: (any Error).self) { try await item.fetch(configuration: config) }
            #expect(IconFixtureProtocol.count(item.url) == 1)
            #expect(item.cached() == nil)
        }
        #expect(IconFixtureProtocol.count(URL(string: "https://other.invalid:8452/favicon.ico")!) == 0)
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.path).isEmpty)
    }

    @Test func refusesRedirectsAndAuthenticationAtBothDelegateLevels() throws {
        let config = SiteIcon.configuration()
        config.protocolClasses = [IconFixtureProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let url = URL(string: "https://sample.invalid:8452/favicon.ico")!
        let task = session.dataTask(with: url)
        let policy = IconRequestPolicy()
        for target in [
            "https://other.invalid", "https://sample.invalid", "https://sample.invalid:8452/login",
            "http://sample.invalid:8452/favicon.ico", url.absoluteString,
        ] {
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: nil)!
            policy.urlSession(
                session, task: task, willPerformHTTPRedirection: response,
                newRequest: URLRequest(url: URL(string: target)!)
            ) { next in
                #expect(next == nil)
            }
        }
        for (method, count, expected) in [
            (NSURLAuthenticationMethodServerTrust, 0, URLSession.AuthChallengeDisposition.performDefaultHandling),
            (NSURLAuthenticationMethodServerTrust, 1, .cancelAuthenticationChallenge),
            (NSURLAuthenticationMethodClientCertificate, 0, .cancelAuthenticationChallenge),
            (NSURLAuthenticationMethodHTTPBasic, 0, .cancelAuthenticationChallenge),
            (NSURLAuthenticationMethodNTLM, 0, .cancelAuthenticationChallenge),
        ] {
            let space = URLProtectionSpace(
                host: "sample.invalid", port: 8452, protocol: "https", realm: nil, authenticationMethod: method)
            let challenge = URLAuthenticationChallenge(
                protectionSpace: space, proposedCredential: nil, previousFailureCount: count, failureResponse: nil,
                error: nil, sender: IconChallengeSender())
            let check: (URLSession.AuthChallengeDisposition, URLCredential?) -> Void = { decision, credential in
                #expect(decision == expected)
                #expect(credential == nil)
            }
            policy.urlSession(session, task: task, didReceive: challenge, completionHandler: check)
            policy.urlSession(session, didReceive: challenge, completionHandler: check)
        }
    }

    @Test func iconFormatsAndPrivateCache() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let origin = "https://sample.invalid:8452"
        let icon = try #require(SiteIcon(origin: origin, root: home))
        let png = Acceptance.png(32, 32)
        var ico = Data([0, 0, 1, 0, 1, 0, 32, 32, 0, 0, 1, 0, 32, 0])
        withUnsafeBytes(of: UInt32(png.count).littleEndian) { ico.append(contentsOf: $0) }
        ico.append(contentsOf: [22, 0, 0, 0])
        ico.append(png)
        let thumbnail = try SiteIcon.thumbnail(ico)
        #expect(ArchiveReader.pngSize(thumbnail)?.0 == 32)
        for invalid in [Data(), Data("<svg />".utf8), Data([0, 0, 1, 0]), Acceptance.png(513, 513)] {
            #expect(throws: ArchiveError.invalid) { try SiteIcon.thumbnail(invalid) }
        }
        try icon.save(thumbnail)
        #expect(SiteIcon(origin: origin, root: home)?.cached() == thumbnail)
        #expect(SiteIcon(origin: "https://sample.invalid", root: home)?.cached() == nil)
        let manager = FileManager.default
        let folder = home.appendingPathComponent("site-icons")
        let files = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        #expect(files.count == 1)
        let file = try #require(files.first)
        #expect(!file.lastPathComponent.contains("sample"))
        #expect(try manager.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int == 0o700)
        #expect(try manager.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        icon.remove()
        #expect(icon.cached() == nil)
        #expect(try manager.contentsOfDirectory(atPath: folder.path).isEmpty)
        let outside = home.appendingPathComponent("original.png")
        try thumbnail.write(to: outside)
        try manager.createSymbolicLink(at: file, withDestinationURL: outside)
        #expect(icon.cached() == nil)
        icon.remove()
        #expect(try Data(contentsOf: outside) == thumbnail)
    }
}
