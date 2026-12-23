import PDFKit
import XCTest
@testable import Stitch

/// L9: one Keychain item that couldn't be read (here, details saved in a format this version can't read)
/// blocked placing a different one: ⌥⌘I with no initials showed the details' error instead of offering to
/// make initials.
@MainActor
final class KeychainProblemTests: XCTestCase {
    var fx: Fixtures!
    private var documents: DocumentController?
    private let testHost = KeychainStore(service: "com.liamblackshawbrown.Stitch.testhost")

    override func setUpWithError() throws {
        fx = try Fixtures()
        SignatureStore.shared.deleteAll()
    }

    override func tearDown() {
        SignatureStore.shared.deleteAll()
        fx.cleanUp()
    }

    func testProblemsAreKeptPerAccount() throws {
        try testHost.saveRaw(Data("not a profile".utf8), account: "profile")
        SignatureStore.shared.reload()
        XCTAssertNotNil(SignatureStore.shared.problem(for: "profile"))
        XCTAssertNil(SignatureStore.shared.problem(for: "initials"))
        XCTAssertNil(SignatureStore.shared.problem(for: "signature"))
        XCTAssertNotNil(SignatureStore.shared.problem, "Settings still shows it")
    }

    func testUnreadableDetailsDontStopMakingInitials() throws {
        try testHost.saveRaw(Data("not a profile".utf8), account: "profile")
        SignatureStore.shared.reload()
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchKeychainProblemTests")!)
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        let c = DocumentWindowController(session: try EditSession(original: fx.textPDF("Doc.pdf", pages: 1, label: "Doc"),
                                                                  password: nil),
                                         prefs: prefs, documents: documents)
        defer {
            if let sheet = c.window?.attachedSheet { c.window?.endSheet(sheet) }
            c.close()
        }
        c.place(.initials, page: 0, at: CGPoint(x: 200, y: 300))
        XCTAssertNotNil(c.window?.attachedSheet, "the pad opens to make initials")
    }
}
