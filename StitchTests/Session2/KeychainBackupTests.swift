import XCTest
@testable import Stitch

/// Damaged Keychain data is copied aside before it can be replaced, but only when no copy existed yet: a second,
/// different damaged value (after another format change) wasn't kept, so saving over it lost it, while the
/// message still said a copy was kept.
final class KeychainBackupTests: XCTestCase {
    private let keychain = KeychainStore(service: "com.liamblackshawbrown.Stitch.session2backuptests")

    override func setUp() { clear() }
    override func tearDown() { clear() }

    private func clear() {
        for account in ["signature", "initials", "profile"] {
            for name in KeychainStore.backupAccounts(account) + [account] { keychain.delete(account: name) }
        }
    }

    func testEachDifferentDamagedValueIsKept() throws {
        try keychain.saveRaw(Data("one".utf8), account: "profile")
        guard case .damaged = keychain.read(Profile.self, account: "profile") else { return XCTFail("expected damaged") }
        XCTAssertEqual(keychain.rawData(account: KeychainStore.backupAccount("profile")), Data("one".utf8))

        try keychain.saveRaw(Data("two".utf8), account: "profile")
        guard case .damaged = keychain.read(Profile.self, account: "profile") else { return XCTFail("expected damaged") }
        XCTAssertEqual(keychain.rawData(account: KeychainStore.backupAccount("profile")), Data("two".utf8),
                       "the copy named in the message is the one just found")
        XCTAssertEqual(keychain.rawData(account: KeychainStore.backupAccounts("profile")[1]), Data("one".utf8),
                       "the older one is kept too")

        _ = keychain.read(Profile.self, account: "profile")
        XCTAssertEqual(keychain.rawData(account: KeychainStore.backupAccount("profile")), Data("two".utf8))
        XCTAssertNil(keychain.rawData(account: KeychainStore.backupAccounts("profile")[2]), "reading again copies nothing")
    }

    @MainActor
    func testRemoveAllDataRemovesEveryCopy() throws {
        try keychain.saveRaw(Data("one".utf8), account: "profile")
        _ = keychain.read(Profile.self, account: "profile")
        try keychain.saveRaw(Data("two".utf8), account: "profile")
        _ = keychain.read(Profile.self, account: "profile")
        let store = SignatureStore(keychain: keychain)
        XCTAssertNil(store.deleteAll())
        for name in KeychainStore.backupAccounts("profile") + ["profile"] {
            XCTAssertNil(keychain.rawData(account: name), name)
        }
    }
}
