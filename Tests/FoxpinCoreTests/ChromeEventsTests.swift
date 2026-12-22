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

    @Test func mapsChromeAutomationErrors() {
        #expect(throws: Reason.unavailable) { try ChromeEvents.decodeReply(reply(13)) }
        #expect(throws: Reason.unavailable) { try ChromeEvents.decodeReply(reply(-1708)) }
        #expect(throws: Reason.permissionDenied) { try ChromeEvents.decodeReply(reply(-1743)) }
        #expect(throws: Reason.timeout) { try ChromeEvents.decodeReply(reply(-1712)) }
        #expect(throws: Reason.targetChanged) { try ChromeEvents.decodeReply(reply(-1728)) }
    }

    @Test func missingOrValidPropertyReply() throws {
        #expect(throws: Reason.targetChanged) { try ChromeEvents.decodeReply(reply()) }
        let valid = reply(0)
        valid.setParam(NSAppleEventDescriptor(string: "ok"), forKeyword: ChromeEvents.code("----"))
        #expect(try ChromeEvents.decodeReply(valid).stringValue == "ok")
    }
}
