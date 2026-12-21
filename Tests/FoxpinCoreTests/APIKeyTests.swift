import Foundation
import FoxpinCore
import Security
import Testing

@testable import FoxpinAudio

/// Simulate Security.framework results without consulting the Mac's Keychain.
struct APIKeyTests {
    @Test func keychainDistinguishesAbsenceFromAnUnreadableItem() throws {
        #expect(throws: Reason.missingKey) { try APIKey.decode(status: errSecItemNotFound, bytes: nil) }
        for status in [errSecInteractionNotAllowed, errSecAuthFailed, errSecUserCanceled, errSecNotAvailable] {
            #expect(throws: Reason.keychainRead) { try APIKey.decode(status: status, bytes: nil) }
        }
        for bytes: Data? in [nil, Data(), Data([0xFF])] {
            #expect(throws: Reason.keychainRead) { try APIKey.decode(status: errSecSuccess, bytes: bytes) }
        }
        #expect(try APIKey.decode(status: errSecSuccess, bytes: Data("fixture".utf8)) == "fixture")
    }

    @Test func credentialFailuresStopPreparationBeforeRecordingOrRetry() throws {
        for reason in [Reason.missingKey, .keychainRead] {
            func fail(_ environment: Bool) throws(Reason) -> String {
                #expect(!environment)
                throw reason
            }
            #expect(throws: reason) {
                try Engines.prepare(.openAI, language: .auto, glossary: "", loadKey: fail)
            }
            let local = try Engines.prepare(.local, language: .auto, glossary: "", loadKey: fail)
            #expect(local is Parakeet)
        }
    }
}
