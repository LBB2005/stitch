import XCTest
@testable import Stitch

/// Saved data: older or newer formats still load, unreadable items are never written over, delete-all
/// clears everything, and each running copy of Stitch keeps its own scratch folder.
@MainActor
final class StorageTests: XCTestCase {
    private let keychain = KeychainStore(service: "com.liamblackshawbrown.Stitch.storagetests")

    override func tearDown() {
        for account in SignatureStore.accounts {
            keychain.delete(account: account)
            keychain.delete(account: KeychainStore.backupAccount(account))
        }
        super.tearDown()
    }

    func testProfileFromAnOlderFormatKeepsWhatItHas() throws {
        let json = #"{"firstName":"Liam","email":"a@b.c","addresses":[{"city":"Los Angeles"}]}"#
        let profile = try JSONDecoder().decode(Profile.self, from: Data(json.utf8))
        XCTAssertEqual(profile.firstName, "Liam")
        XCTAssertEqual(profile.email, "a@b.c")
        XCTAssertEqual(profile.lastName, "")
        XCTAssertEqual(profile.addresses.first?.city, "Los Angeles")
        XCTAssertEqual(profile.addresses.first?.label, "Home")
    }

    func testProfileIgnoresFieldsItDoesntKnow() throws {
        let json = #"{"firstName":"Liam","favouriteColour":"blue"}"#
        XCTAssertEqual(try JSONDecoder().decode(Profile.self, from: Data(json.utf8)).firstName, "Liam")
    }

    func testExtractBaseName() {
        let lease = URL(fileURLWithPath: "/tmp/Lease.pdf")
        XCTAssertEqual(OutputNaming.extractBaseName(original: lease, displayPages: [2]), "Lease (page 3)")
        XCTAssertEqual(OutputNaming.extractBaseName(original: lease, displayPages: [2, 3, 4]), "Lease (pages 3–5)")
        XCTAssertEqual(OutputNaming.extractBaseName(original: lease, displayPages: [0, 2]), "Lease (2 pages)")
    }

    func testProfileRoundTrips() throws {
        var profile = Profile(firstName: "A", lastName: "B", emails: [Profile.Email(address: "c"), Profile.Email(label: "School", address: "g")],
                              phone: "d", studentID: "e", dateOfBirth: "f", passportNumber: "X1234567", driversLicense: "D7654321")
        profile.addresses = [Profile.Address(label: "School", street: "1 Main", city: "LA", zip: "90007")]
        XCTAssertEqual(try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(profile)), profile)
    }

    func testOlderEmailBecomesTheDefault() throws {
        let profile = try JSONDecoder().decode(Profile.self, from: Data(#"{"email":"a@b.c"}"#.utf8))
        XCTAssertEqual(profile.emails.map(\.address), ["a@b.c"])
        // Once there's a list, the old key is ignored.
        let both = try JSONDecoder().decode(Profile.self, from: Data(#"{"email":"old@b.c","emails":[{"label":"School","address":"new@b.c"}]}"#.utf8))
        XCTAssertEqual(both.emails.map(\.address), ["new@b.c"])
    }

    func testDefaultEmailAndMakingAnotherTheDefault() {
        var profile = Profile(emails: [Profile.Email(label: "Personal", address: ""), Profile.Email(label: "Personal", address: "me@x.com"),
                                       Profile.Email(label: "School", address: "me@usc.edu")])
        XCTAssertEqual(profile.email, "me@x.com", "blank emails are skipped")
        XCTAssertEqual(profile.value(.email, email: 1), "me@usc.edu")
        XCTAssertEqual(profile.value(.email, email: 9), "me@x.com", "a gone index falls back to the default")
        profile.makeDefaultEmail(profile.emails[2].id)
        XCTAssertEqual(profile.email, "me@usc.edu")
        XCTAssertEqual(profile.emails.count, 3)
    }

    func testSignatureListLoadsTheOlderSingleSignature() throws {
        let old = #"{"text":"LBB","fontName":"SnellRoundhand","aspect":3}"#
        let saved = try JSONDecoder().decode(SavedSignatures.self, from: Data(old.utf8))
        XCTAssertEqual(saved.items.map(\.text), ["LBB"])
        let two = SavedSignatures(items: [Signature.typed("A", fontName: "SnellRoundhand")!, Signature.typed("B", fontName: "SnellRoundhand")!])
        XCTAssertEqual(try JSONDecoder().decode(SavedSignatures.self, from: JSONEncoder().encode(two)), two)
    }

    func testSeveralSignaturesWithADefault() throws {
        // An older single signature in the Keychain loads as the default.
        try keychain.save(Signature.typed("Old", fontName: "SnellRoundhand")!, account: "signature")
        let store = SignatureStore(keychain: keychain)
        XCTAssertEqual(store.signature?.text, "Old")
        try store.addSignature(Signature.typed("Formal", fontName: "SnellRoundhand")!, initials: false)
        try store.addSignature(Signature.typed("Quick", fontName: "SnellRoundhand")!, initials: false)
        XCTAssertEqual(store.signatures.map(\.text), ["Old", "Formal", "Quick"])
        try store.makeDefaultSignature(at: 2, initials: false)
        XCTAssertEqual(store.signature?.text, "Quick")
        XCTAssertEqual(store.signature(at: 1, initials: false)?.text, "Old")
        // Changing the default replaces only it; deleting it promotes the next one.
        try store.setSignature(Signature.typed("Quick 2", fontName: "SnellRoundhand")!, initials: false)
        XCTAssertEqual(store.signatures.map(\.text), ["Quick 2", "Old", "Formal"])
        try store.setSignature(nil, initials: false)
        XCTAssertEqual(store.signature?.text, "Old")
        try store.removeSignature(at: 1, initials: false)
        XCTAssertEqual(store.signatures.map(\.text), ["Old"])
        XCTAssertNil(store.initials, "initials are a separate list")
        // It's all in the Keychain, in order.
        XCTAssertEqual(SignatureStore(keychain: keychain).signatures.map(\.text), ["Old"])
        try store.removeSignature(at: 0, initials: false)
        XCTAssertNil(keychain.rawData(account: "signature"), "an empty list deletes the item")
    }

    func testSignatureFromAnOlderFormat() throws {
        let typed = try JSONDecoder().decode(Signature.self, from: Data(#"{"text":"LBB","fontName":"SnellRoundhand","aspect":3}"#.utf8))
        XCTAssertEqual(typed.style, .typed)
        XCTAssertEqual(typed.text, "LBB")
        let drawn = try JSONDecoder().decode(Signature.self, from: Data(#"{"strokes":[[[0,0],[1,1]]],"aspect":2}"#.utf8))
        XCTAssertEqual(drawn.style, .drawn)
        XCTAssertEqual(drawn.inkWidth, 0.03)
    }

    func testReadTellsMissingFromDamaged() throws {
        guard case .missing = keychain.read(Profile.self, account: "profile") else { return XCTFail("expected missing") }
        try keychain.saveRaw(Data("not json".utf8), account: "profile")
        guard case .damaged = keychain.read(Profile.self, account: "profile") else { return XCTFail("expected damaged") }
        // The unreadable bytes are kept aside before anything can replace them.
        XCTAssertEqual(keychain.rawData(account: KeychainStore.backupAccount("profile")), Data("not json".utf8))
    }

    func testDamagedDetailsAreBackedUpThenCanBeReplaced() throws {
        try keychain.saveRaw(Data("[1,2".utf8), account: "profile")
        let store = SignatureStore(keychain: keychain)
        XCTAssertNotNil(store.problem)
        XCTAssertEqual(store.profile, Profile())
        try store.setProfile(Profile(firstName: "New"))
        XCTAssertEqual(keychain.load(Profile.self, account: "profile")?.firstName, "New")
        XCTAssertEqual(keychain.rawData(account: KeychainStore.backupAccount("profile")), Data("[1,2".utf8))
    }

    func testStoreLoadsAndSavesEachItemSeparately() throws {
        let store = SignatureStore(keychain: keychain)
        XCTAssertNil(store.problem)
        let sig = try XCTUnwrap(Signature.typed("Liam", fontName: "SnellRoundhand"))
        let ini = try XCTUnwrap(Signature.typed("LB", fontName: "SnellRoundhand"))
        try store.setSignature(sig, initials: false)
        try store.setSignature(ini, initials: true)
        try store.setProfile(Profile(firstName: "Liam"))

        let again = SignatureStore(keychain: keychain)
        XCTAssertEqual(again.signature, sig)
        XCTAssertEqual(again.initials, ini)
        XCTAssertEqual(again.profile.firstName, "Liam")

        try again.setSignature(nil, initials: true)
        XCTAssertNil(SignatureStore(keychain: keychain).initials)
        XCTAssertEqual(SignatureStore(keychain: keychain).signature, sig)
    }

    func testDeleteAllRemovesEverythingIncludingBackups() throws {
        let store = SignatureStore(keychain: keychain)
        try store.setSignature(try XCTUnwrap(Signature.typed("Liam", fontName: "SnellRoundhand")), initials: false)
        try store.setProfile(Profile(firstName: "Liam"))
        try keychain.saveRaw(Data("old".utf8), account: KeychainStore.backupAccount("initials"))

        store.deleteAll()
        XCTAssertNil(store.signature)
        XCTAssertEqual(store.profile, Profile())
        for account in SignatureStore.accounts {
            XCTAssertNil(keychain.rawData(account: account), account)
            XCTAssertNil(keychain.rawData(account: KeychainStore.backupAccount(account)), account)
        }
    }

    func testScratchFoldersArePerRunningCopy() throws {
        XCTAssertEqual(Workspace.root.lastPathComponent, String(ProcessInfo.processInfo.processIdentifier))
        XCTAssertTrue(Workspace.root.path.hasPrefix(FileManager.default.temporaryDirectory.path))

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("StitchLeftovers-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let names = ["111", "222", "old-uuid-folder", Workspace.root.lastPathComponent]
        for name in names {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        Workspace.clearLeftovers(in: folder) { $0 == 111 }
        let left = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        XCTAssertEqual(left, ["111", Workspace.root.lastPathComponent])
    }

    func testThisProcessCountsAsRunning() {
        XCTAssertTrue(Workspace.processIsRunning(ProcessInfo.processInfo.processIdentifier))
    }
}
