import Foundation
import Observation

/// First-launch setup, shown on the empty Stitch window's canvas (`OnboardingView`): what Stitch does,
/// default PDF app, your details, a signature, and the menu bar icon. Every step can be skipped. It comes
/// back where you left off until it's finished or skipped; Stitch → Welcome to Stitch… shows it again.
///
/// Details and signatures saved before this run are never shown or written over: that's Settings' job,
/// behind Touch ID.
@MainActor
@Observable
final class Onboarding {
    enum Step: String, CaseIterable { case welcome, defaultApp, info, signature, menuBar }

    /// What `Preferences.onboardingStep` holds once setup is over.
    static let done = "done"

    private(set) var step: Step
    /// Which way the last move went, for the slide.
    private(set) var forward = true
    private(set) var error: String?

    var firstName = ""
    var lastName = ""
    var email = ""
    var phone = ""

    /// False when details were already saved (or couldn't be read): they stay locked.
    let canEditInfo: Bool

    /// Finished or skipped: the window goes back to the empty canvas.
    @ObservationIgnored var onEnd: (() -> Void)?
    @ObservationIgnored private let prefs: Preferences
    @ObservationIgnored private let store: SignatureStore
    /// False when shown again from the menu, or in a demo: where you are isn't remembered.
    @ObservationIgnored private let remembers: Bool
    @ObservationIgnored private var committed = ["", "", "", ""]
    @ObservationIgnored private var emailID = UUID()
    private var madeSignature: Signature?
    private var madeInitials: Signature?

    init(prefs: Preferences, store: SignatureStore, at first: Step? = nil) {
        self.prefs = prefs
        self.store = store
        remembers = first == nil && Self.isPending(prefs)
        step = first ?? prefs.onboardingStep.flatMap(Step.init) ?? .welcome
        canEditInfo = store.profile.isEmpty && store.problem == nil
    }

    // MARK: who sees it

    /// Once per launch, before any file opens: decides whether this is a new user. Someone who already has
    /// recent files, a signature or details is marked as done, so their Keychain isn't read for this again.
    static func prepare(prefs: Preferences, store: @autoclosure () -> SignatureStore) {
        guard prefs.onboardingStep == nil else { return }
        prefs.onboardingStep = prefs.recentBookmarks.isEmpty && isEmpty(store()) ? Step.welcome.rawValue : done
    }

    private static func isEmpty(_ store: SignatureStore) -> Bool {
        store.problem == nil && store.signatures.isEmpty && store.allInitials.isEmpty && store.profile.isEmpty
    }

    static func isPending(_ prefs: Preferences) -> Bool {
        prefs.onboardingStep.flatMap(Step.init) != nil
    }

    // MARK: moving

    var isFirst: Bool { step == Step.allCases.first }
    var isLast: Bool { step == Step.allCases.last }

    func next() {
        guard saveInfo() else { return }
        guard let i = Step.allCases.firstIndex(of: step), i + 1 < Step.allCases.count else { return end() }
        go(to: Step.allCases[i + 1], forward: true)
    }

    func back() {
        guard let i = Step.allCases.firstIndex(of: step), i > 0 else { return }
        error = nil
        go(to: Step.allCases[i - 1], forward: false)
    }

    private func go(to step: Step, forward: Bool) {
        self.forward = forward
        self.step = step
        if remembers { prefs.onboardingStep = step.rawValue }
    }

    /// Always gets you out, even when the Keychain won't take what was typed.
    func skipAll() {
        leave()
        end()
    }

    private func end() {
        if remembers { prefs.onboardingStep = Self.done }
        onEnd?()
    }

    /// The window is closing or a file is taking it over: keep what was typed, and come back here next time.
    func leave() { _ = saveInfo() }

    // MARK: your details

    private var typed: [String] {
        [firstName, lastName, email, phone].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// The name typed here, to start the signature pad's Type tab with.
    var suggestedName: String? {
        let name = typed.prefix(2).filter { !$0.isEmpty }.joined(separator: " ")
        return canEditInfo && !name.isEmpty ? name : nil
    }

    /// Writes only these four details, on top of whatever Settings may have saved meanwhile.
    private func saveInfo() -> Bool {
        let typed = typed
        guard canEditInfo, typed != committed else { return true }
        var profile = store.profile
        profile.firstName = typed[0]
        profile.lastName = typed[1]
        profile.phone = typed[3]
        profile.emails.removeAll { $0.id == emailID }
        if !typed[2].isEmpty { profile.emails.insert(Profile.Email(id: emailID, address: typed[2]), at: 0) }
        do {
            try store.setProfile(profile)
            committed = typed
            error = nil
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    // MARK: signature

    /// The signature (or initials) made in this run, which can be shown and redone without Touch ID.
    func made(initials: Bool) -> Signature? { initials ? madeInitials : madeSignature }

    func canMakeSignature(initials: Bool) -> Bool {
        store.problem == nil && (store.list(initials: initials).isEmpty || made(initials: initials) != nil)
    }

    func saveSignature(_ signature: Signature, initials: Bool) {
        guard canMakeSignature(initials: initials) else { return }
        do {
            // The list was empty, so the default is the one made here.
            try store.setSignature(signature, initials: initials)
            if initials { madeInitials = signature } else { madeSignature = signature }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
