import XCTest
@testable import Stitch

/// First-launch setup: who sees it, picking up where you left off, and never losing or overwriting details.
@MainActor
final class OnboardingTests: XCTestCase {
    private let keychain = KeychainStore(service: "com.liamblackshawbrown.Stitch.onboardingtests")
    private let suite = "StitchOnboardingTests"

    private func clear() {
        UserDefaults().removePersistentDomain(forName: suite)
        for account in SignatureStore.accounts { keychain.delete(account: account) }
    }

    override func setUp() async throws { clear() }
    override func tearDown() async throws { clear() }

    /// A fresh `Preferences` each time, as after a relaunch.
    private func prefs() -> Preferences { Preferences(defaults: UserDefaults(suiteName: suite)!) }
    private func store() -> SignatureStore { SignatureStore(keychain: keychain) }

    // MARK: who sees it

    func testANewUserGetsIt() {
        let p = prefs()
        Onboarding.prepare(prefs: p, store: store())
        XCTAssertTrue(Onboarding.isPending(p))
        XCTAssertTrue(Onboarding.isPending(prefs()), "still pending after a relaunch")
    }

    func testSomeoneAlreadySetUpDoesnt() throws {
        let withRecents = prefs()
        withRecents.recentBookmarks = [Data([1])]
        Onboarding.prepare(prefs: withRecents, store: store())
        XCTAssertFalse(Onboarding.isPending(withRecents))

        clear()
        let s = store()
        try s.addSignature(Signature.typed("A", fontName: "SnellRoundhand")!, initials: false)
        let withSignature = prefs()
        Onboarding.prepare(prefs: withSignature, store: s)
        XCTAssertFalse(Onboarding.isPending(withSignature))
    }

    /// Opening a PDF (or saving a signature) before finishing doesn't make a new user look set up.
    func testStaysPendingOnceStarted() {
        let p = prefs()
        Onboarding.prepare(prefs: p, store: store())
        p.recentBookmarks = [Data([1])]
        let later = prefs()
        Onboarding.prepare(prefs: later, store: store())
        XCTAssertTrue(Onboarding.isPending(later))
    }

    // MARK: moving through it

    func testGoesThroughEveryStepThenNeverComesBack() {
        let p = prefs()
        Onboarding.prepare(prefs: p, store: store())
        let o = Onboarding(prefs: p, store: store())
        var ended = false
        o.onEnd = { ended = true }
        var seen = [o.step]
        while !ended {
            o.next()
            if !ended { seen.append(o.step) }
        }
        XCTAssertEqual(seen, Onboarding.Step.allCases)
        let later = prefs()
        Onboarding.prepare(prefs: later, store: store())
        XCTAssertFalse(Onboarding.isPending(later))
    }

    func testPicksUpWhereYouLeftOff() {
        let p = prefs()
        Onboarding.prepare(prefs: p, store: store())
        let o = Onboarding(prefs: p, store: store())
        o.next()
        o.next()
        o.back()
        o.next()
        o.leave()
        XCTAssertEqual(Onboarding(prefs: prefs(), store: store()).step, o.step)
        XCTAssertNotEqual(o.step, .welcome)
    }

    func testBackStopsAtTheFirstStep() {
        let o = Onboarding(prefs: prefs(), store: store())
        o.back()
        XCTAssertEqual(o.step, .welcome)
    }

    func testSkippingEndsItForGood() {
        let p = prefs()
        Onboarding.prepare(prefs: p, store: store())
        let o = Onboarding(prefs: p, store: store())
        var ended = false
        o.onEnd = { ended = true }
        o.skipAll()
        XCTAssertTrue(ended)
        XCTAssertFalse(Onboarding.isPending(prefs()))
    }

    /// Opened again from the menu: starts over, and closing it halfway doesn't bring it back at launch.
    func testReplayingDoesntMakeItPendingAgain() {
        let p = prefs()
        Onboarding.prepare(prefs: p, store: store())
        Onboarding(prefs: p, store: store()).skipAll()
        let again = Onboarding(prefs: p, store: store())
        XCTAssertEqual(again.step, .welcome)
        again.next()
        again.leave()
        XCTAssertFalse(Onboarding.isPending(prefs()))
    }

    // MARK: your info

    private func atInfo(_ s: SignatureStore) -> Onboarding {
        let o = Onboarding(prefs: prefs(), store: s)
        while o.step != .info { o.next() }
        return o
    }

    func testContinueSavesTrimmedDetails() {
        let s = store()
        let o = atInfo(s)
        o.firstName = " Ada "
        o.lastName = "Lovelace"
        o.email = " ada@example.com "
        o.phone = "555"
        o.next()
        XCTAssertEqual(store().profile.fullName, "Ada Lovelace")
        XCTAssertEqual(store().profile.email, "ada@example.com")
        XCTAssertEqual(store().profile.phone, "555")
        XCTAssertEqual(o.suggestedName, "Ada Lovelace")
    }

    func testGoingBackToChangeDetailsDoesntDuplicateTheEmail() {
        let s = store()
        let o = atInfo(s)
        o.firstName = "Ada"
        o.email = "old@example.com"
        o.next()
        o.back()
        o.email = "new@example.com"
        o.next()
        XCTAssertEqual(s.profile.emails.map(\.address), ["new@example.com"])
        o.back()
        o.email = ""
        o.next()
        XCTAssertTrue(s.profile.emails.isEmpty)
        XCTAssertEqual(s.profile.firstName, "Ada")
    }

    func testClosingTheWindowKeepsTypedDetails() {
        let o = atInfo(store())
        o.firstName = "Ada"
        o.leave()
        XCTAssertEqual(store().profile.firstName, "Ada")
    }

    func testContinuingWithNothingTypedSavesNothing() {
        let o = atInfo(store())
        o.next()
        XCTAssertNil(keychain.rawData(account: "profile"))
        XCTAssertNil(o.error)
    }

    /// Details saved before this run are never shown (that needs Touch ID) or written over.
    func testSavedDetailsAreLeftAlone() throws {
        let s = store()
        var existing = Profile(firstName: "Grace", studentID: "42")
        existing.emails = [Profile.Email(address: "grace@example.com")]
        try s.setProfile(existing)
        let o = atInfo(s)
        XCTAssertFalse(o.canEditInfo)
        XCTAssertEqual(o.firstName, "")
        XCTAssertEqual(o.suggestedName, nil)
        o.firstName = "Someone"
        o.next()
        XCTAssertEqual(store().profile, existing)
    }

    /// Something added in Settings while setup is open survives.
    func testKeepsWhatSettingsAddedMeanwhile() throws {
        let s = store()
        let o = atInfo(s)
        o.firstName = "Ada"
        o.next()
        var p = s.profile
        p.studentID = "42"
        try s.setProfile(p)
        o.back()
        o.phone = "555"
        o.next()
        XCTAssertEqual(s.profile.studentID, "42")
        XCTAssertEqual(s.profile.phone, "555")
    }

    // MARK: signature

    func testMakesAndRedoesOneSignature() {
        let s = store()
        let o = Onboarding(prefs: prefs(), store: s)
        XCTAssertTrue(o.canMakeSignature(initials: false))
        o.saveSignature(Signature.typed("Ada", fontName: "SnellRoundhand")!, initials: false)
        o.saveSignature(Signature.typed("A. L.", fontName: "SnellRoundhand")!, initials: false)
        XCTAssertEqual(s.signatures.map(\.text), ["A. L."])
        XCTAssertEqual(o.made(initials: false)?.text, "A. L.")
        XCTAssertNil(o.made(initials: true))
    }

    func testSavedSignatureIsLeftAlone() throws {
        let s = store()
        try s.addSignature(Signature.typed("Grace", fontName: "SnellRoundhand")!, initials: false)
        let o = Onboarding(prefs: prefs(), store: s)
        XCTAssertFalse(o.canMakeSignature(initials: false))
        XCTAssertTrue(o.canMakeSignature(initials: true))
        o.saveSignature(Signature.typed("Ada", fontName: "SnellRoundhand")!, initials: false)
        XCTAssertEqual(s.signatures.map(\.text), ["Grace"])
    }
}
