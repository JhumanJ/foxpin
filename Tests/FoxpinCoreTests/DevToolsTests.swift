import Foundation
import FoxpinCore
import Testing

@testable import FoxpinMac

struct DevToolsTests {
    private let tab = TabIdentity(
        window: "42", tab: "3", bounds: Box(0, 0, 1200, 900),
        url: "https://demo.test/edit?id=15#preview", mode: "normal")

    private func page(_ address: String) -> CDPObject {
        ["type": "page", "url": address, "targetId": "id"]
    }

    @Test func endpointCanOnlySupplyAPort() throws {
        for bad in ["-1", "0", "99999", "123456", "http://other.test", "9222/other", "9222 ", "+1234"] {
            #expect(ChromeEndpoint.port(in: Data((bad + "\n/path").utf8)) == nil)
        }
        #expect(ChromeEndpoint.port(in: Data("9222\nws://remote.invalid/path".utf8)) == 9222)
        #expect(!ChromeEndpoint.owns(pid: -1, port: 9222))
    }

    @Test func refusesDuplicatesDifferentQueriesAndNonPages() throws {
        let target = page(tab.url)
        let missingHash = page("https://demo.test/edit?id=15")
        #expect(try DevToolsPage.target([target], tab: tab) == "id")
        #expect(try DevToolsPage.target([missingHash], tab: tab) == "id")
        #expect(throws: Reason.ambiguousWindow) { try DevToolsPage.target([target, missingHash], tab: tab) }
        for other: CDPObject in [
            page("https://demo.test/edit?id=16"), page("https://demo.test/edit?id=15#other"),
            ["type": "iframe", "url": tab.url, "targetId": "id"],
            ["type": "page", "url": tab.url, "subtype": "prerender", "targetId": "id"],
        ] {
            #expect(throws: Reason.targetChanged) { try DevToolsPage.target([other], tab: tab) }
        }
    }

    @Test func verifiedWindowAndShortLivedPageSession() throws {
        var methods: [String] = []
        var window = 23
        var fail = false
        var moved = false
        var closed = false
        func read(_ target: TabIdentity) throws -> Data {
            methods.removeAll()
            return try DevToolsPage.inspect(
                "probe()", tab: target, deadline: 123,
                send: { method, args, session, limit in
                    methods.append(method)
                    #expect(limit == 123)
                    #expect(session == (method == "Runtime.evaluate" ? "temporary" : nil))
                    switch method {
                    case "Target.getTargets": return ["targetInfos": [page(tab.url)]]
                    case "Browser.getWindowForTarget":
                        #expect(args["targetId"] as? String == "id")
                        return ["windowId": window]
                    case "Target.attachToTarget":
                        #expect(args["flatten"] as? Bool == true)
                        return ["sessionId": "temporary"]
                    case "Target.getTargetInfo":
                        return ["targetInfo": page(moved ? "https://other.invalid/" : tab.url)]
                    case "Runtime.evaluate":
                        #expect((args["expression"] as? String)?.contains("document.visibilityState") == true)
                        #expect(args["allowUnsafeEvalBlockedByCSP"] as? Bool == false)
                        #expect(args["returnByValue"] as? Bool == true)
                        if fail { return ["exceptionDetails": CDPObject()] }
                        return ["result": ["type": "string", "value": "ok"]]
                    case "Target.detachFromTarget":
                        #expect(args["sessionId"] as? String == "temporary")
                        return [:]
                    default: throw Reason.unavailable
                    }
                }, close: { closed = true })
        }
        let hidden = TabIdentity(window: "42", tab: "3", bounds: tab.bounds, url: tab.url, mode: "incognito")
        #expect(throws: Reason.privateWindow) { try read(hidden) }
        #expect(methods.isEmpty)
        #expect(throws: Reason.targetChanged) { try read(tab) }
        #expect(!methods.contains("Target.attachToTarget"))
        window = 42
        #expect(try read(tab) == Data("ok".utf8))
        #expect(
            methods == [
                "Target.getTargets", "Browser.getWindowForTarget", "Target.attachToTarget",
                "Target.getTargetInfo", "Runtime.evaluate", "Target.detachFromTarget",
            ])
        moved = true
        #expect(throws: Reason.targetChanged) { try read(tab) }
        #expect(!methods.contains("Runtime.evaluate") && methods.last == "Target.detachFromTarget")
        moved = false
        fail = true
        #expect(throws: Reason.invalidResponse) { try read(tab) }
        #expect(methods.last == "Target.detachFromTarget")
        #expect(!closed)
    }

    @Test func disconnectedMarkersNeverPromptAndOlderWarningsRoundTrip() throws {
        let connection = ChromeDevTools()
        #expect(throws: Reason.devToolsDisconnected) {
            try connection.read("probe()", tab: tab, pid: getpid(), deadline: 1)
        }
        let legacy = Data(#""jsDisabled""#.utf8)
        let warning = try JSONDecoder().decode(Reason.self, from: legacy)
        #expect(try JSONEncoder().encode(warning) == legacy)
    }
}
