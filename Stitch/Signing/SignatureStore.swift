import Foundation
import LocalAuthentication
import Observation
import Security

/// Codable values in the login Keychain (generic passwords under Stitch's service name).
struct KeychainStore: Sendable {
    var service = "com.liamblackshawbrown.Stitch"

    enum Failure: LocalizedError {
        case status(OSStatus)
        /// The saved item couldn't be read, so Stitch won't write over it.
        case wontOverwrite(String)
        var errorDescription: String? {
            switch self {
            case .status(let s): (SecCopyErrorMessageString(s, nil) as String?) ?? "Keychain error \(s)"
            case .wontOverwrite(let what):
                "Stitch couldn't read your saved \(what) from the Keychain, so it won't save over it. Quit and reopen Stitch, and choose Always Allow if macOS asks."
            }
        }
    }

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    /// What a read found. `damaged` means the bytes were there but didn't decode (a newer or older format);
    /// they've been copied to `<account>.unreadable` so saving over them loses nothing.
    enum Read<T> {
        case found(T)
        case missing
        case damaged
        case inaccessible(String)
    }

    func read<T: Decodable>(_ type: T.Type, account: String) -> Read<T> {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess, let data = out as? Data else {
            return .inaccessible(Failure.status(status).localizedDescription)
        }
        if let value = try? JSONDecoder().decode(T.self, from: data) { return .found(value) }
        keepAside(data, account: account)
        return .damaged
    }

    func load<T: Decodable>(_ type: T.Type, account: String) -> T? {
        if case .found(let value) = read(type, account: account) { return value }
        return nil
    }

    static func backupAccount(_ account: String) -> String { account + ".unreadable" }

    /// Every unreadable copy that may be kept for `account`: the newest (`backupAccount`) first, then older ones.
    static func backupAccounts(_ account: String) -> [String] {
        [backupAccount(account)] + (2...keptBackups).map { "\(backupAccount(account)).\($0)" }
    }

    static let keptBackups = 5

    /// Copies unreadable bytes to `backupAccount` (the copy the message names) before anything can replace them.
    /// A different value found later (after another format change) goes there too, and the older copies move
    /// down one; past `keptBackups` the oldest is dropped. The same bytes found again copy nothing.
    private func keepAside(_ data: Data, account: String) {
        let names = Self.backupAccounts(account)
        let kept = names.map { rawData(account: $0) }
        if kept.contains(data) { return }
        // Move each copy down one, oldest first, so none is overwritten before it's moved.
        for i in stride(from: names.count - 1, to: 0, by: -1) {
            if let older = kept[i - 1] { try? saveRaw(older, account: names[i]) }
        }
        try? saveRaw(data, account: names[0])
    }

    func rawData(account: String) -> Data? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    func save<T: Encodable>(_ value: T, account: String) throws {
        try saveRaw(try JSONEncoder().encode(value), account: account)
    }

    func saveRaw(_ data: Data, account: String) throws {
        let q = query(account)
        let status = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = q
            add[kSecValueData as String] = data
            add[kSecAttrLabel as String] = "Stitch \(account)"
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            add[kSecAttrSynchronizable as String] = false   // this Mac only, never iCloud Keychain
            let added = SecItemAdd(add as CFDictionary, nil)
            guard added == errSecSuccess else { throw Failure.status(added) }
        } else if status != errSecSuccess {
            throw Failure.status(status)
        }
    }

    /// Removes the item and returns the Keychain's answer; see `checkDelete`.
    @discardableResult
    func delete(account: String) -> OSStatus {
        SecItemDelete(query(account) as CFDictionary)
    }

    /// An item that's already gone counts as removed.
    static func checkDelete(_ status: OSStatus) throws {
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.status(status) }
    }
}

/// Your signature, initials and form-filling details, kept in the Keychain on this Mac only.
@MainActor
@Observable
final class SignatureStore {
    static let shared = SignatureStore(keychain: defaultKeychain)

    /// Debug builds never touch the installed app's entries: they're signed differently, so reading them would stop
    /// at a Keychain prompt, and a test run must never save over your real signature. The test host, demo runs
    /// (`-StitchDemo`, `scripts/winshot.sh`) and other Debug runs each get their own, and start empty: every
    /// Debug build is signed afresh, so reading what an earlier build saved would put a Keychain prompt on screen.
    /// (Deleting never asks.) Nothing in them is ever a real signature.
    private static var defaultKeychain: KeychainStore {
        #if DEBUG
        let service = AppDelegate.isTesting ? "com.liamblackshawbrown.Stitch.testhost"
            : UserDefaults.standard.string(forKey: "StitchDemo") != nil ? "com.liamblackshawbrown.Stitch.demo"
            : "com.liamblackshawbrown.Stitch.debug"
        let store = KeychainStore(service: service)
        for account in accounts {
            store.delete(account: account)
            for name in KeychainStore.backupAccounts(account) { store.delete(account: name) }
        }
        return store
        #else
        return KeychainStore()
        #endif
    }

    /// Every saved signature, default first.
    private(set) var signatures: [Signature] = []
    /// Every saved set of initials, default first.
    private(set) var allInitials: [Signature] = []
    private(set) var profile = Profile()

    /// The default signature (what ⌥⌘S, Sign Here and To-Do use).
    var signature: Signature? { signatures.first }
    /// The default initials (what ⌥⌘I and Initial All use).
    var initials: Signature? { allInitials.first }

    func list(initials isInitials: Bool) -> [Signature] { isInitials ? allInitials : signatures }

    /// The signature (or initials) at `index`, or the default when that one's gone.
    func signature(at index: Int, initials isInitials: Bool) -> Signature? {
        let list = list(initials: isInitials)
        return list.indices.contains(index) ? list[index] : list.first
    }
    /// What couldn't be read, by account ("signature", "initials", "profile"). One unreadable item never
    /// stands in the way of the others: placing initials only cares about the initials.
    private(set) var problems: [String: String] = [:]
    /// The first problem, in account order: what Settings shows.
    var problem: String? { Self.accounts.lazy.compactMap { self.problems[$0] }.first }
    func problem(for account: String) -> String? { problems[account] }
    static func account(initials: Bool) -> String { initials ? "initials" : "signature" }

    @ObservationIgnored private let keychain: KeychainStore
    /// Accounts that exist but couldn't be read: never written over until a reload reads them.
    @ObservationIgnored private var unreadable: Set<String> = []

    static let accounts = ["signature", "initials", "profile"]

    init(keychain: KeychainStore = KeychainStore()) {
        self.keychain = keychain
        reload()
    }

    func reload() {
        unreadable = []
        problems = [:]
        signatures = value(keychain.read(SavedSignatures.self, account: "signature"), account: "signature")?.items ?? []
        allInitials = value(keychain.read(SavedSignatures.self, account: "initials"), account: "initials")?.items ?? []
        profile = value(keychain.read(Profile.self, account: "profile"), account: "profile") ?? Profile()
    }

    private func value<T>(_ read: KeychainStore.Read<T>, account: String) -> T? {
        switch read {
        case .found(let value): return value
        case .missing: return nil
        case .damaged:
            problems[account] = "Your saved \(Self.label(account)) was in a format this version can't read. A copy is kept in your Keychain as “Stitch \(KeychainStore.backupAccount(account))”."
            return nil
        case .inaccessible(let why):
            unreadable.insert(account)
            problems[account] = "Couldn't read your saved \(Self.label(account)) from the Keychain (\(why)). Quit and reopen Stitch, and choose Always Allow if macOS asks."
            return nil
        }
    }

    static func label(_ account: String) -> String {
        account == "profile" ? "details" : account
    }

    private func guardWritable(_ account: String) throws {
        guard !unreadable.contains(account) else { throw KeychainStore.Failure.wontOverwrite(Self.label(account)) }
    }

    /// Replaces the default signature (or initials); nil deletes it, and the next one becomes the default.
    func setSignature(_ value: Signature?, initials isInitials: Bool) throws {
        var list = list(initials: isInitials)
        if let value {
            if list.isEmpty { list = [value] } else { list[0] = value }
        } else if !list.isEmpty {
            list.removeFirst()
        }
        try setList(list, initials: isInitials)
    }

    /// Adds another signature (or initials). The first one saved is the default.
    func addSignature(_ value: Signature, initials isInitials: Bool) throws {
        try setList(list(initials: isInitials) + [value], initials: isInitials)
    }

    /// Replaces the one at `index`.
    func replaceSignature(at index: Int, with value: Signature, initials isInitials: Bool) throws {
        var list = list(initials: isInitials)
        guard list.indices.contains(index) else { return try addSignature(value, initials: isInitials) }
        list[index] = value
        try setList(list, initials: isInitials)
    }

    /// What to ask before deleting one: the Keychain has no undo, so a drawn signature can't be brought back.
    nonisolated static func deleteQuestion(initials: Bool) -> (title: String, message: String) {
        (initials ? "Delete these initials?" : "Delete this signature?",
         "It can't be brought back. PDFs you already signed with it keep it.")
    }

    func removeSignature(at index: Int, initials isInitials: Bool) throws {
        var list = list(initials: isInitials)
        guard list.indices.contains(index) else { return }
        list.remove(at: index)
        try setList(list, initials: isInitials)
    }

    /// Moves the one at `index` to the top, making it the default.
    func makeDefaultSignature(at index: Int, initials isInitials: Bool) throws {
        var list = list(initials: isInitials)
        guard list.indices.contains(index), index > 0 else { return }
        list.insert(list.remove(at: index), at: 0)
        try setList(list, initials: isInitials)
    }

    private func setList(_ list: [Signature], initials isInitials: Bool) throws {
        let account = Self.account(initials: isInitials)
        try guardWritable(account)
        if list.isEmpty {
            try KeychainStore.checkDelete(keychain.delete(account: account))
        } else {
            try keychain.save(SavedSignatures(items: list), account: account)
        }
        if isInitials { allInitials = list } else { signatures = list }
    }

    func setProfile(_ value: Profile) throws {
        try guardWritable("profile")
        try keychain.save(value, account: "profile")
        profile = value
    }

    /// Removes the signature, initials, details and any unreadable copies from this Mac's Keychain.
    /// Every item is tried. If the Keychain refuses any delete, what's still saved is read back and the first
    /// error is returned (nil: everything is gone).
    @discardableResult
    func deleteAll() -> (any Error)? {
        var failure: Error?
        for account in Self.accounts {
            for name in [account] + KeychainStore.backupAccounts(account) {
                do { try KeychainStore.checkDelete(keychain.delete(account: name)) } catch { failure = failure ?? error }
            }
        }
        if let failure {
            reload()
            return failure
        }
        signatures = []
        allInitials = []
        profile = Profile()
        unreadable = []
        problems = [:]
        return nil
    }
}

/// What the "signature" and "initials" Keychain items hold: every saved one, default first. Items saved
/// before Stitch kept several are a single `Signature`, which loads as a list of one.
struct SavedSignatures: Codable, Equatable, Sendable {
    var items: [Signature]

    init(items: [Signature]) { self.items = items }

    init(from decoder: Decoder) throws {
        // Check for the key first: `Signature` decodes leniently, so it would also "read" this wrapper.
        if let c = try? decoder.container(keyedBy: CodingKeys.self), c.contains(.items) {
            items = try c.decode([Signature].self, forKey: .items)
        } else {
            items = [try Signature(from: decoder)]
        }
    }
}

/// Asks for Touch ID (or the Mac's password) before a saved signature, initials or your details are used.
@MainActor
enum BiometricGate {
    private static var lastSuccess: Date?

    /// Within this many seconds of the last success, don't ask again (Settings → "Don't ask again for 5 minutes").
    static var graceSeconds: TimeInterval = 0

    /// Seconds left before the grace period after the last Touch ID runs out (nil: none left, or no grace).
    static var graceRemaining: TimeInterval? {
        guard graceSeconds > 0, let last = lastSuccess else { return nil }
        let left = graceSeconds - Date().timeIntervalSince(last)
        return left > 0 ? left : nil
    }

    static func authorize(_ reason: String) async -> Bool {
        #if DEBUG
        // Unit tests, and Debug runs driven by a script with `-StitchSkipTouchID YES` (no Touch ID sheet on the
        // person's screen). Compiled out of Release, so nothing can skip Touch ID there.
        if AppDelegate.isTesting || UserDefaults.standard.bool(forKey: "StitchSkipTouchID") { return true }
        #endif
        if graceRemaining != nil { return true }
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // No Touch ID and no password set up: nothing to check against.
            return true
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            if ok { lastSuccess = Date() }
            return ok
        } catch {
            return false
        }
    }
}
