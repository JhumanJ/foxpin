import AppKit
import FoxpinCore
import Testing

@testable import FoxpinMac

struct ChromeEventsTests {
    private func reply(_ status: Int32? = nil) -> NSAppleEventDescriptor {
        let response = NSAppleEventDescriptor(
            eventClass: ChromeEvents.code("aevt"), eventID: ChromeEvents.code("ansr"),
            targetDescriptor: nil, returnID: 1, transactionID: 0)
        if let status {
            response.setParam(NSAppleEventDescriptor(int32: status), forKeyword: ChromeEvents.code("errn"))
        }
        return response
    }

    @Test func onlyChromeJavaScriptRejectionConfirmsDisabledSetting() {
        #expect(throws: Reason.jsDisabled) { try ChromeEvents.decodeReply(reply(12), javascript: true) }
        #expect(throws: Reason.unavailable) { try ChromeEvents.decodeReply(reply(12), javascript: false) }
        // Chromium reports a DevTools policy restriction separately.
        #expect(throws: Reason.unavailable) { try ChromeEvents.decodeReply(reply(13), javascript: true) }
        #expect(throws: Reason.unavailable) { try ChromeEvents.decodeReply(reply(-1708), javascript: true) }
        #expect(throws: Reason.permissionDenied) { try ChromeEvents.decodeReply(reply(-1743), javascript: true) }
        #expect(throws: Reason.timeout) { try ChromeEvents.decodeReply(reply(-1712), javascript: true) }
        #expect(throws: Reason.targetChanged) { try ChromeEvents.decodeReply(reply(-1728), javascript: true) }
    }

    @Test func missingOrValidReplyDoesNotImplyJavaScriptRejection() throws {
        #expect(throws: Reason.invalidResponse) { try ChromeEvents.decodeReply(reply(), javascript: true) }
        #expect(throws: Reason.targetChanged) { try ChromeEvents.decodeReply(reply(), javascript: false) }
        let valid = reply(0)
        valid.setParam(NSAppleEventDescriptor(string: "ok"), forKeyword: ChromeEvents.code("----"))
        #expect(try ChromeEvents.decodeReply(valid, javascript: true).stringValue == "ok")
    }
}
