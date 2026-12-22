import AppKit
import Darwin
import FoxpinCore

/// Only a Chrome-owned listener on the local Mac is eligible. Ignore the WebSocket
/// path in the file. The browser endpoint requests approval in running Chrome.
enum ChromeEndpoint {
    static func port(in data: Data) -> UInt16? {
        guard data.count <= 256, let end = data.firstIndex(of: 10), (1...5).contains(end),
            data[..<end].allSatisfy({ (48...57).contains($0) }),
            let port = UInt16(String(decoding: data[..<end], as: UTF8.self)), port > 0
        else { return nil }
        return port
    }

    static func discover(pid: pid_t) -> URL? {
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome/DevToolsActivePort")
        guard let data = try? Data(contentsOf: path), let port = port(in: data), owns(pid: pid, port: port) else {
            return nil
        }
        return URL(string: "ws://127.0.0.1:\(port)/devtools/browser")
    }

    static func owns(pid: pid_t, port: UInt16) -> Bool {
        guard pid > 0 else { return false }
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0, bytes < 4_194_304 else { return false }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = Array(repeating: proc_fdinfo(), count: Int(bytes) / stride + 64)
        let size = Int32(fds.count * stride)
        let length = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, size)
        guard length > 0, length <= size else { return false }
        for fd in fds.prefix(Int(length) / stride) where fd.proc_fdtype == PROX_FDTYPE_SOCKET {
            var info = socket_fdinfo()
            let capacity = Int32(MemoryLayout.size(ofValue: info))
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, capacity) == capacity,
                info.psi.soi_family == AF_INET, info.psi.soi_kind == SOCKINFO_TCP
            else { continue }
            let tcp = info.psi.soi_proto.pri_tcp
            if tcp.tcpsi_state == TSI_S_LISTEN,
                UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport)) == port,
                tcp.tcpsi_ini.insi_laddr.ina_46.i46a_addr4.s_addr == inet_addr("127.0.0.1")
            {
                return true
            }
        }
        return false
    }
}

typealias CDPObject = [String: Any]

/// One explicit browser connection. Requests run serially off the main thread.
final class DevToolsSocket: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    private final class Pending {
        let ready = DispatchSemaphore(value: 0)
        let id: Int
        let session: String?
        var response: Result<CDPObject, Reason> = .failure(.devToolsDisconnected)
        init(_ id: Int, _ session: String?) {
            self.id = id
            self.session = session
        }
    }

    let pid: pid_t
    private let lock = NSLock()
    private var nextID = 0
    private var pending: Pending?
    private var closed = false
    var isClosed: Bool { lock.withLock { closed } }
    private var session: URLSession!
    private var task: URLSessionWebSocketTask!
    private let onClose: @Sendable () -> Void

    init(pid: pid_t, url: URL, onClose: @escaping @Sendable () -> Void) {
        self.pid = pid
        self.onClose = onClose
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForRequest = 120
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        task = session.webSocketTask(with: url)
        task.maximumMessageSize = 4 * 1024 * 1024
    }

    func open() throws {
        task.resume()
        receive()
        let result = try call("Browser.getVersion", deadline: DispatchTime.now().uptimeNanoseconds + 90_000_000_000)
        guard let product = result["product"] as? String, product.contains("Chrome/") else {
            throw Reason.invalidResponse
        }
    }

    func urlSession(
        _ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?
    ) {}

    func urlSession(
        _ session: URLSession, webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) { close() }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) { completionHandler(nil) }

    func close() {
        let notify = lock.withLock {
            guard !closed else { return false }
            closed = true
            pending?.ready.signal()
            pending = nil
            return true
        }
        guard notify else { return }
        task.cancel(with: .goingAway, reason: nil)
        session.invalidateAndCancel()
        onClose()
    }

    private func receive() {
        task.receive { [weak self] response in
            guard let self else { return }
            guard case .success(.string(let text)) = response,
                let message = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? CDPObject
            else {
                close()
                return
            }
            // Ignore notifications, including target attachment and detachment.
            lock.withLock {
                guard let call = self.pending, (message["id"] as? Int) == call.id,
                    (message["sessionId"] as? String) == call.session
                else { return }
                if let result = message["result"] as? CDPObject, message["error"] == nil {
                    call.response = .success(result)
                } else {
                    call.response = .failure(.targetChanged)
                }
                self.pending = nil
                call.ready.signal()
            }
            if !isClosed { receive() }
        }
    }

    func call(_ method: String, _ params: CDPObject = [:], session: String? = nil, deadline: UInt64) throws -> CDPObject
    {
        guard DispatchTime.now().uptimeNanoseconds < deadline else { throw Reason.timeout }
        let request = try lock.withLock {
            guard !closed else { throw Reason.devToolsDisconnected }
            guard pending == nil else { throw Reason.busy }
            nextID += 1
            let call = Pending(nextID, session)
            pending = call
            return call
        }
        var body: CDPObject = ["id": request.id, "method": method, "params": params]
        if let session { body["sessionId"] = session }
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else {
            close()
            throw Reason.invalidResponse
        }
        task.send(.string(String(decoding: payload, as: UTF8.self))) { [weak self] error in
            if error != nil { self?.close() }
        }
        guard request.ready.wait(timeout: DispatchTime(uptimeNanoseconds: deadline)) == .success else {
            // A timed-out attach can leave a session we never received an ID for.
            close()
            throw Reason.timeout
        }
        return try request.response.get()
    }
}

enum DevToolsPage {
    static func target(_ targets: [CDPObject], tab: TabIdentity) throws -> String {
        guard tab.mode == "normal", Privacy.origin(tab.url) != nil,
            let url = URL(string: tab.url), url.user == nil, url.password == nil
        else { throw Reason.excluded }
        let withoutFragment = String(tab.url.prefix(while: { $0 != "#" }))
        let candidates = targets.filter {
            guard $0["type"] as? String == "page", $0["subtype"] == nil, let address = $0["url"] as? String
            else { return false }
            // Some Chrome versions omit the fragment in TargetInfo.
            return address == tab.url || address == withoutFragment
        }
        guard candidates.count <= 1 else { throw Reason.ambiguousWindow }
        guard let id = candidates.first?["targetId"] as? String, !id.isEmpty else { throw Reason.targetChanged }
        return id
    }

    /// Keep the browser connection, but attach only for this one authorized read.
    static func inspect(
        _ program: String, tab: TabIdentity, deadline: UInt64,
        send: (String, CDPObject, String?, UInt64) throws -> CDPObject, close: () -> Void
    ) throws -> Data {
        guard tab.mode == "normal" else { throw Reason.privateWindow }
        let list = try send("Target.getTargets", ["filter": [["type": "page"]]], nil, deadline)
        guard let pages = list["targetInfos"] as? [CDPObject] else { throw Reason.invalidResponse }
        let id = try target(pages, tab: tab)
        let window = try send("Browser.getWindowForTarget", ["targetId": id], nil, deadline)
        guard let windowID = window["windowId"] as? Int, String(windowID) == tab.window else {
            throw Reason.targetChanged
        }
        let attached = try send("Target.attachToTarget", ["targetId": id, "flatten": true], nil, deadline)
        guard let session = attached["sessionId"] as? String, !session.isEmpty else {
            close()
            throw Reason.invalidResponse
        }
        defer {
            do {
                _ = try send("Target.detachFromTarget", ["sessionId": session], nil, deadline)
            } catch { close() }
        }
        // The user can switch tabs or reload between target discovery and attachment.
        let current = try send("Target.getTargetInfo", ["targetId": id], nil, deadline)
        guard let info = current["targetInfo"] as? CDPObject, try target([info], tab: tab) == id else {
            throw Reason.targetChanged
        }
        let result = try send(
            "Runtime.evaluate",
            [
                "expression": "document.visibilityState === 'visible' ? (\n" + program + "\n) : null",
                "returnByValue": true, "silent": true,
                "allowUnsafeEvalBlockedByCSP": false, "timeout": 220,
            ], session, deadline)
        guard result["exceptionDetails"] == nil, let value = result["result"] as? CDPObject
        else { throw Reason.invalidResponse }
        if value["subtype"] as? String == "null" { throw Reason.targetChanged }
        guard
            value["type"] as? String == "string", let text = value["value"] as? String, text.utf8.count <= 32768
        else { throw Reason.invalidResponse }
        return Data(text.utf8)
    }
}

package enum DevToolsState: Sendable {
    case offline, settings, approval, connected
}

/// Opening a connection is an explicit setup action. Neither ordinary clicks
/// nor markers can start a session, reopen the browser, or retry a refusal.
package final class ChromeDevTools: @unchecked Sendable {
    private let lock = NSLock()
    private var socket: DevToolsSocket?
    private var approved = false
    private let setup = EventQueue()

    func connected(pid: pid_t) -> Bool {
        lock.withLock { approved && socket?.pid == pid && socket?.isClosed == false }
    }

    package func disconnect() {
        let previous = lock.withLock {
            defer {
                socket = nil
                approved = false
            }
            return socket
        }
        previous?.close()
    }

    func read(_ program: String, tab: TabIdentity, pid: pid_t, deadline: UInt64) throws -> Data {
        guard let current = lock.withLock({ approved ? socket : nil }), current.pid == pid, !current.isClosed else {
            throw Reason.devToolsDisconnected
        }
        return try DevToolsPage.inspect(program, tab: tab, deadline: deadline, send: current.call, close: current.close)
    }

    package func connect(
        pid: pid_t, progress: @escaping @MainActor @Sendable (DevToolsState) -> Void,
        onClose: @escaping @MainActor @Sendable () -> Void
    ) async throws {
        try Task.checkCancellation()
        guard Diagnostics.chromePID == pid else { throw Reason.targetChanged }
        if connected(pid: pid) { return }
        disconnect()
        var endpoint = ChromeEndpoint.discover(pid: pid)
        var created: (window: String, tab: String)?
        if endpoint == nil {
            await progress(.settings)
            created = await setup.perform(fallback: nil, budget: 1_000_000_000) { deadline in
                try? ChromeEvents(pid: pid, deadline: deadline).openSettings()
            }
            await activate(pid)
            for _ in 0..<180 {
                try await Task.sleep(for: .milliseconds(500))
                guard Diagnostics.chromePID == pid else { throw Reason.targetChanged }
                endpoint = ChromeEndpoint.discover(pid: pid)
                if endpoint != nil { break }
            }
        }
        guard let endpoint else { throw Reason.devToolsDisconnected }
        try Task.checkCancellation()
        await progress(.approval)
        await activate(pid)
        try Task.checkCancellation()
        let client = DevToolsSocket(pid: pid, url: endpoint) {
            Task { @MainActor in onClose() }
        }
        lock.withLock { socket = client }
        do {
            try Task.checkCancellation()
            let result: Reason? = await setup.perform(
                fallback: Reason.busy, timeout: Reason.timeout, budget: 91_000_000_000
            ) { _ in
                do {
                    try client.open()
                    return nil
                } catch { return error as? Reason ?? .devToolsDisconnected }
            }
            if let result { throw result }
            try Task.checkCancellation()
            try lock.withLock {
                guard socket === client, !client.isClosed else { throw Reason.devToolsDisconnected }
                approved = true
            }
        } catch {
            client.close()
            throw error
        }
        if let created {
            await setup.perform(fallback: (), budget: 1_000_000_000) { deadline in
                try? ChromeEvents(pid: pid, deadline: deadline).closeSettings(window: created.window, tab: created.tab)
            }
        }
        try Task.checkCancellation()
        guard connected(pid: pid) else { throw Reason.devToolsDisconnected }
        await progress(.connected)
    }

    @MainActor private func activate(_ pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid), app.bundleIdentifier == ChromeEvents.bundleID
        else { return }
        NSApp.yieldActivation(to: app)
        _ = app.activate(from: .current, options: [])
    }
}
