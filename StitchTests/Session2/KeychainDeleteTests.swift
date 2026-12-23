import Security
import XCTest
@testable import Stitch

/// L8: SecItemDelete's answer was thrown away, so Settings said "Removed" even when the Keychain refused, and
/// the signature came back on the next launch.
@MainActor
final class KeychainDeleteTests: XCTestCase {
    func testAMissingItemCountsAsRemoved() throws {
        XCTAssertNoThrow(try KeychainStore.checkDelete(errSecSuccess))
        XCTAssertNoThrow(try KeychainStore.checkDelete(errSecItemNotFound))
    }

    func testARefusedDeleteIsAnError() {
        for status in [errSecAuthFailed, errSecInteractionNotAllowed, errSecUserCanceled] {
            XCTAssertThrowsError(try KeychainStore.checkDelete(status), "\(status)")
        }
    }

    func testDeletingEverythingOnAnEmptyStoreSucceeds() {
        let store = SignatureStore(keychain: KeychainStore(service: "com.liamblackshawbrown.Stitch.storagetests"))
        XCTAssertNil(store.deleteAll())
        XCTAssertNil(store.deleteAll(), "deleting again is still fine")
        XCTAssertTrue(store.signatures.isEmpty)
    }

    func testDeletingASavedSignatureRemovesItFromTheKeychain() throws {
        let keychain = KeychainStore(service: "com.liamblackshawbrown.Stitch.storagetests")
        let store = SignatureStore(keychain: keychain)
        defer { store.deleteAll() }
        try store.addSignature(XCTUnwrap(Signature.typed("Liam", fontName: "Snell Roundhand")), initials: false)
        XCTAssertEqual(SignatureStore(keychain: keychain).signatures.count, 1)
        XCTAssertNil(store.deleteAll())
        XCTAssertTrue(SignatureStore(keychain: keychain).signatures.isEmpty, "a fresh launch finds nothing")
    }
}
