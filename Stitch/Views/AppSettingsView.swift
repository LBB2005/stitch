import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// The Stitch window's Settings (⌘,): default PDF app, date format, Touch ID, signatures and your info.
/// The menu bar panel keeps its own settings screen exactly as it was.
@MainActor
enum SettingsOpener {
    enum Tab: Hashable { case general, signatures, yourInfo }

    @MainActor @Observable final class State { var tab: Tab = .general }
    static let state = State()
    private static var controller: NSWindowController?
    static var prefs: Preferences?
    static var documents: DocumentController?
    #if DEBUG
    /// Demo screenshots only (`-StitchDemo appsettings-…`): the Signatures and Your Info tabs open unlocked.
    static var demoUnlocked = false
    #endif

    /// False except in Debug demo screenshots.
    static var startsUnlocked: Bool {
        #if DEBUG
        return demoUnlocked
        #else
        return false
        #endif
    }

    static func open(tab: Tab) {
        state.tab = tab
        documents?.becomeApp()
        // Something saved couldn't be read earlier (a Keychain prompt was denied): try again.
        if SignatureStore.shared.problem != nil { SignatureStore.shared.reload() }
        if controller == nil, let prefs {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 520),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = "Stitch Settings"
            window.isRestorable = false
            window.tabbingMode = .disallowed
            window.contentView = NSHostingView(rootView: AppSettingsView()
                .environment(prefs).environment(state).environment(SignatureStore.shared))
            window.contentMinSize = NSSize(width: 520, height: 480)
            window.center()
            window.setFrameAutosaveName("StitchSettingsWindow")
            controller = NSWindowController(window: window)
        }
        controller?.window?.makeKeyAndOrderFront(nil)
    }
}

struct AppSettingsView: View {
    @Environment(SettingsOpener.State.self) private var state

    var body: some View {
        @Bindable var state = state
        TabView(selection: $state.tab) {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }.tag(SettingsOpener.Tab.general)
            SignatureSettings().tabItem { Label("Signatures", systemImage: "signature") }.tag(SettingsOpener.Tab.signatures)
            YourInfoSettings().tabItem { Label("Your Info", systemImage: "person.text.rectangle") }.tag(SettingsOpener.Tab.yourInfo)
        }
        .padding(20)
        .frame(minWidth: 520, maxWidth: .infinity, minHeight: 480, maxHeight: .infinity)
    }
}

struct GeneralSettings: View {
    @Environment(Preferences.self) private var prefs
    @State private var isDefault = DefaultPDFApp.isStitch
    @State private var error: String?

    var body: some View {
        @Bindable var prefs = prefs
        Form {
            Section {
                LabeledContent("Default PDF app") {
                    if isDefault {
                        Label("Stitch is your PDF app", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                    } else {
                        Button("Make Stitch the Default PDF App") {
                            DefaultPDFApp.makeStitch { ok, message in
                                isDefault = ok
                                error = message
                            }
                        }
                    }
                }
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
                Text("PDFs then open here with a double-click. Finder's Open With → Stitch always works. For right-click → Services → “Sign or Edit with Stitch”, switch it on once in System Settings → Keyboard → Keyboard Shortcuts → Services.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Date format", selection: $prefs.dateFormat) {
                    ForEach(Preferences.dateFormats, id: \.self) { f in
                        Text(Self.sample(f)).tag(f)
                    }
                }
                Toggle("Don't ask for Touch ID again for 5 minutes", isOn: $prefs.touchIDGrace)
                    .onChange(of: prefs.touchIDGrace) { _, on in BiometricGate.graceSeconds = on ? 300 : 0 }
            }
            Section {
                Picker("Ask AI model", selection: $prefs.aiModel) {
                    ForEach(Preferences.aiModels, id: \.alias) { Text($0.name).tag($0.alias) }
                }
                Text("Ask AI uses your own Claude Code and its sign-in. Nothing is sent until you ask. \(AIAnalysis.cliStatus(AIAnalysis.findCLI()))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            YourDataSection()
            Section {
                Text("Saving always makes a new file next to the original (Lease_signed.pdf or Lease_edited.pdf). The original is never written to. If that folder can't be written, copies go to \(FileManager.default.displayName(atPath: prefs.saveFolder.path)).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { isDefault = DefaultPDFApp.isStitch }
    }

    static func sample(_ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f.string(from: .now)
    }
}

private struct SignatureSettings: View {
    @Environment(SignatureStore.self) private var store
    /// The pad: which list, and which one to change (nil: add a new one).
    @State private var editing: Edit?
    @State private var deleting: Edit?
    @State private var error: String?
    /// Saved signatures are only shown, changed or deleted after Touch ID.
    @State private var unlocked = SettingsOpener.startsUnlocked

    private struct Edit: Identifiable {
        let initials: Bool
        let index: Int?
        var id: String { "\(initials)-\(index.map(String.init) ?? "new")" }
    }

    var body: some View {
        Form {
            if let problem = store.problem { ProblemNote(text: problem) }
            section(title: "Signatures", initials: false)
            section(title: "Initials", initials: true)
            if !unlocked, store.signature != nil || store.initials != nil {
                Button("Show With Touch ID") { unlock() }
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            Text("Stored as vector strokes (or typed text) in your login Keychain, only on this Mac. Stitch asks for Touch ID before showing, changing or using any of them. The default is what ⌥⌘S, ⌥⌘I and the To-Do list use; the others are in the Sign panel.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .confirmationDialog(SignatureStore.deleteQuestion(initials: deleting?.initials ?? false).title,
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { edit in
            Button("Delete", role: .destructive) {
                if let index = edit.index { attempt { try store.removeSignature(at: index, initials: edit.initials) } }
            }
        } message: { edit in
            Text(SignatureStore.deleteQuestion(initials: edit.initials).message)
        }
        .sheet(item: $editing) { edit in
            SignaturePad(initials: edit.initials, suggestedName: unlocked ? store.profile.fullName : nil) { result in
                if let result {
                    attempt {
                        if let index = edit.index {
                            try store.replaceSignature(at: index, with: result, initials: edit.initials)
                        } else {
                            try store.addSignature(result, initials: edit.initials)
                        }
                    }
                }
                editing = nil
            }
        }
    }

    private func unlock() {
        Task { if await BiometricGate.authorize("show your saved signature") { unlocked = true } }
    }

    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    @ViewBuilder private func section(title: String, initials: Bool) -> some View {
        let list = store.list(initials: initials)
        let noun = initials ? "Initials" : "Signature"
        Section(title) {
            if list.isEmpty {
                LabeledContent("None saved") {
                    Button("Create…") { editing = Edit(initials: initials, index: nil) }
                }
            } else if !unlocked {
                Label(list.count == 1 ? "1 saved" : "\(list.count) saved", systemImage: "lock.fill").foregroundStyle(.secondary)
            } else {
                ForEach(list.indices, id: \.self) { i in
                    HStack(spacing: 10) {
                        SignaturePreview(signature: list[i])
                            .frame(width: 140, height: 44)
                        if i == 0 {
                            Text("Default").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        } else {
                            Button("Make Default") { attempt { try store.makeDefaultSignature(at: i, initials: initials) } }
                        }
                        Spacer()
                        Button("Change…") { editing = Edit(initials: initials, index: i) }
                        Button("Delete", role: .destructive) { deleting = Edit(initials: initials, index: i) }
                    }
                }
                Button(initials ? "Add More Initials…" : "Add Another \(noun)…") { editing = Edit(initials: initials, index: nil) }
            }
        }
    }
}

struct SignaturePreview: View {
    let signature: Signature

    var body: some View {
        Canvas { ctx, size in
            ctx.withCGContext { cg in
                cg.translateBy(x: 0, y: size.height)
                cg.scaleBy(x: 1, y: -1)
                signature.draw(in: cg, size: size, color: NSColor.labelColor.cgColor)
            }
        }
        .padding(4)
        .background(Theme.cell, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

private struct YourInfoSettings: View {
    @Environment(SignatureStore.self) private var store
    @State private var unlocked = false
    @State private var draft = Profile()
    @State private var saved = true
    @State private var error: String?

    var body: some View {
        Group {
            if unlocked {
                Form {
                    if let problem = store.problem { ProblemNote(text: problem) }
                    Section("You") {
                        TextField("First name", text: $draft.firstName)
                        TextField("Last name", text: $draft.lastName)
                        TextField("Phone", text: $draft.phone)
                        TextField("Student ID", text: $draft.studentID)
                        TextField("Date of birth", text: $draft.dateOfBirth, prompt: Text("MM/DD/YYYY"))
                    }
                    Section {
                        ForEach($draft.emails) { $e in
                            let isDefault = e.id == draft.emails.first?.id
                            HStack {
                                TextField("Label", text: $e.label, prompt: Text("Personal, School…"))
                                    .labelsHidden()
                                    .frame(width: 110)
                                TextField("Email", text: $e.address, prompt: Text("name@example.com"))
                                    .labelsHidden()
                                if isDefault {
                                    Text("Default").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                } else {
                                    Button("Make Default") { draft.makeDefaultEmail(e.id) }
                                }
                                Button {
                                    draft.emails.removeAll { $0.id == e.id }
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .buttonStyle(.borderless)
                                .help("Remove this email")
                            }
                        }
                        Button("Add Email") {
                            draft.emails.append(Profile.Email(label: draft.emails.isEmpty ? "Personal" : "School"))
                        }
                    } header: {
                        Text("Emails")
                    } footer: {
                        Text("Fill My Info uses the default, unless a field names another one's label (“School Email”).")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Section {
                        TextField("Passport number", text: $draft.passportNumber)
                        TextField("Driver's license number", text: $draft.driversLicense)
                    } header: {
                        Text("ID Numbers")
                    } footer: {
                        Text("Only the numbers. Keep scans of the documents themselves somewhere encrypted, not in Stitch.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach($draft.addresses) { $a in
                        Section {
                            TextField("Label", text: $a.label, prompt: Text("School, Mailing, Home…"))
                            TextField("Street", text: $a.street)
                            TextField("Apt / Suite", text: $a.street2)
                            TextField("City", text: $a.city)
                            HStack {
                                TextField("State", text: $a.state)
                                TextField("ZIP", text: $a.zip)
                            }
                            TextField("Country", text: $a.country)
                            Button("Remove This Address", role: .destructive) {
                                draft.addresses.removeAll { $0.id == a.id }
                            }
                        } header: {
                            Text(a.label.isEmpty ? "Address" : a.label + " Address")
                        }
                    }
                    Section {
                        Button("Add Address") {
                            draft.addresses.append(Profile.Address(label: draft.addresses.isEmpty ? "Home" : "Mailing"))
                        }
                        if let error { Text(error).foregroundStyle(.red).font(.caption) }
                        Text("Stored only on this Mac, in your login Keychain. Used by My Info → Fill Matching Fields, which asks for Touch ID first.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
                .onChange(of: draft) { _, _ in saved = false }
                // A bar of its own: without one the form's text scrolled visibly behind the Save button.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        Divider()
                        HStack {
                            Spacer()
                            if !saved { Text("Saves when you close Settings").font(.caption).foregroundStyle(.secondary) }
                            Button("Save") { save() }
                            .keyboardShortcut("s")
                            .disabled(saved)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                    }
                    .background(.bar)
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "touchid").font(.system(size: 36)).foregroundStyle(.secondary)
                    Text("Your details are locked").font(.headline)
                    Button("Show With Touch ID") { unlock() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if SettingsOpener.startsUnlocked, !unlocked {
                draft = store.profile
                unlocked = true
                saved = true
            }
            if !unlocked { unlock() }
        }
        // Closing Settings or switching tabs never throws away typed details.
        .onDisappear { if unlocked, !saved { save() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            if (note.object as? NSWindow)?.title == "Stitch Settings", unlocked, !saved { save() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            if unlocked, !saved { save() }
        }
    }

    private func save() {
        do {
            try store.setProfile(draft)
            saved = true
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func unlock() {
        Task {
            if await BiometricGate.authorize("show your saved details") {
                draft = store.profile
                unlocked = true
                saved = true
            }
        }
    }
}

/// Where Stitch keeps your things, and a way to remove them.
private struct YourDataSection: View {
    @Environment(SignatureStore.self) private var store
    @State private var confirming = false
    @State private var done = false
    @State private var error: String?

    var body: some View {
        Section("Your Data") {
            Text("Your signature, initials and details are in your login Keychain; settings and recent files are in Stitch's preferences. All of it belongs to your user account on this Mac only: other people who log in to this Mac can't see it, and it's never synced or uploaded.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                if done { Label("Removed", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary) }
                if let error {
                    Label("Not all of it was removed: \(error)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Delete My Signature, Info and Recents…", role: .destructive) { confirming = true }
            }
        }
        .confirmationDialog("Delete your saved signature, initials, details and recent files list?",
                            isPresented: $confirming) {
            Button("Delete", role: .destructive) {
                SettingsOpener.documents?.clearRecents()
                error = store.deleteAll()?.localizedDescription
                done = error == nil
            }
        } message: {
            Text("This can't be undone. PDFs you saved stay where they are.")
        }
    }
}

/// A saved item that couldn't be read.
private struct ProblemNote: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(.orange)
    }
}

/// Makes Stitch the app that opens PDFs on a double-click.
@MainActor
enum DefaultPDFApp {
    static var isStitch: Bool {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: .pdf) else { return false }
        return Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    static func makeStitch(_ done: @escaping @MainActor (Bool, String?) -> Void) {
        NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: .pdf) { error in
            Task { @MainActor in
                if let error { done(false, "Couldn't change it: \(error.localizedDescription)") } else { done(isStitch, nil) }
            }
        }
    }
}
