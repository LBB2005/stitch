import AppKit
import SwiftUI
import UserNotifications

/// First-launch setup on the Stitch window's canvas, one step at a time.
struct OnboardingView: View {
    let controller: StartWindowController
    let documents: DocumentController
    @Bindable var onboarding: Onboarding

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch onboarding.step {
                case .welcome: WelcomeStep()
                case .defaultApp: DefaultAppStep()
                case .info: InfoStep(onboarding: onboarding)
                case .signature: SignatureStep(onboarding: onboarding)
                case .menuBar: MenuBarStep(controller: controller, documents: documents)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 400, alignment: .top)
            .id(onboarding.step)
            .transition(.asymmetric(insertion: .move(edge: onboarding.forward ? .trailing : .leading),
                                    removal: .move(edge: onboarding.forward ? .leading : .trailing))
                .combined(with: .opacity))

            if let error = onboarding.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 12)
            }
            footer
        }
        .padding(28)
        .frame(maxWidth: 560)
        .clipped()
        .modifier(CardGlass())
    }

    private var footer: some View {
        ZStack {
            HStack(spacing: 7) {
                ForEach(Onboarding.Step.allCases, id: \.self) { step in
                    Circle()
                        .fill(step == onboarding.step ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: 6, height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \((Onboarding.Step.allCases.firstIndex(of: onboarding.step) ?? 0) + 1) of \(Onboarding.Step.allCases.count)")
            HStack(spacing: 12) {
                if !onboarding.isFirst {
                    Button("Back") { move { onboarding.back() } }
                        .buttonStyle(SecondaryButtonStyle(height: 30, fullWidth: false))
                }
                if !onboarding.isLast {
                    Button("Skip Setup") { onboarding.skipAll() }
                        .buttonStyle(LinkButtonStyle())
                        .help("Everything here is also in Settings (⌘,)")
                }
                Spacer()
                Button(onboarding.isFirst ? "Get Started" : onboarding.isLast ? "Start Using Stitch" : "Continue") {
                    move { onboarding.next() }
                }
                .buttonStyle(PrimaryButtonStyle(height: 30, fullWidth: false))
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func move(_ change: () -> Void) {
        withAnimation(.snappy(duration: 0.28), change)
    }
}

// MARK: - pieces

/// Symbol, title and one line under it, at the top of each step.
private struct StepHeader<Icon: View>: View {
    let title: String
    let text: String
    @ViewBuilder var icon: Icon

    var body: some View {
        VStack(spacing: 8) {
            icon.frame(height: 64)
            Text(title)
                .font(.system(size: 20, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 420)
        }
        .padding(.bottom, 22)
    }
}

extension StepHeader where Icon == StepSymbol {
    init(symbol: String, title: String, text: String) {
        self.init(title: title, text: text) { StepSymbol(name: symbol) }
    }
}

private struct StepSymbol: View {
    let name: String
    var body: some View {
        Image(systemName: name)
            .font(.system(size: 38, weight: .light))
            .foregroundStyle(Color.accentColor)
            .accessibilityHidden(true)
    }
}

private struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 440)
            .padding(.top, 14)
    }
}

// MARK: - steps

private struct WelcomeStep: View {
    var body: some View {
        VStack(spacing: 0) {
            StepHeader(title: "Welcome to Stitch", text: "Here's what it does, then a few quick things to set up.") {
                Image(nsImage: NSApp.applicationIconImage).resizable().scaledToFit().accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 16) {
                feature("signature", "Sign, fill and edit", "Open a PDF to add your signature, fill in a form or change its text.")
                feature("doc.on.doc", "Merge into one PDF", "Drop in PDFs, photos, Office files and CSVs. Lecture 10 goes after Lecture 9.")
                feature("arrow.down.right.and.arrow.up.left", "Fit upload limits", "Stitch shrinks big PDFs so they're ready for an AI chat or a form.")
            }
            .frame(maxWidth: 420)
            Note("Stitch never changes what's in your original files, and they stay on this Mac.")
        }
    }

    private func feature(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct DefaultAppStep: View {
    @State private var isDefault = DefaultPDFApp.isStitch
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            StepHeader(symbol: "doc.badge.gearshape", title: "Open PDFs with Stitch",
                       text: "Make Stitch your default PDF app, and a double-click opens any PDF ready to sign.")
            if isDefault {
                Label("Stitch is your PDF app", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.green)
                    .frame(height: 32)
            } else {
                Button("Make Stitch the Default PDF App") {
                    DefaultPDFApp.makeStitch { ok, message in
                        isDefault = ok
                        error = message
                    }
                }
                .buttonStyle(SecondaryButtonStyle(height: 32, fullWidth: false))
            }
            if let error {
                Text(error).font(.system(size: 12)).foregroundStyle(.red).padding(.top, 10)
            }
            if !isDefault {
                Note("Prefer to keep your current app? In Finder, right-click a PDF and choose Open With → Stitch.")
            }
        }
        .onAppear { isDefault = DefaultPDFApp.isStitch }
    }
}

private struct InfoStep: View {
    @Bindable var onboarding: Onboarding
    @Environment(Preferences.self) private var prefs
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var prefs = prefs
        VStack(spacing: 0) {
            StepHeader(symbol: "person.text.rectangle", title: "Fill forms faster",
                       text: "Stitch can type these into a form's matching fields for you. All of them are optional.")
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
                if onboarding.canEditInfo {
                    row("Name") {
                        HStack(spacing: 8) {
                            TextField("First name", text: $onboarding.firstName).textContentType(.givenName).focused($focused)
                            TextField("Last name", text: $onboarding.lastName).textContentType(.familyName)
                        }
                    }
                    row("Email") { TextField("Email", text: $onboarding.email, prompt: Text(verbatim: "name@example.com")).textContentType(.emailAddress) }
                    row("Phone") { TextField("Phone", text: $onboarding.phone).textContentType(.telephoneNumber) }
                } else {
                    row("Details") {
                        HStack {
                            Label("Already saved", systemImage: "lock.fill").foregroundStyle(.secondary)
                            Spacer()
                            Button("Open Settings…") { SettingsOpener.open(tab: .yourInfo) }.buttonStyle(LinkButtonStyle())
                        }
                    }
                }
                row("Dates") {
                    Picker("Date format", selection: $prefs.dateFormat) {
                        ForEach(Preferences.dateFormats, id: \.self) { Text(GeneralSettings.sample($0)).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 13))
            .frame(maxWidth: 420)
            Note("Saved in your login Keychain on this Mac. Add addresses, other emails and ID numbers in Settings → Your Info.")
        }
        // After the slide, or the field editor draws in the wrong place.
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            focused = onboarding.canEditInfo
        }
    }

    private func row(_ label: String, @ViewBuilder _ content: () -> some View) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            content()
        }
    }
}

private struct SignatureStep: View {
    let onboarding: Onboarding
    @Environment(SignatureStore.self) private var store
    @State private var pad: Pad?

    private struct Pad: Identifiable {
        let initials: Bool
        var id: Bool { initials }
    }

    var body: some View {
        VStack(spacing: 0) {
            StepHeader(symbol: "signature", title: "Add your signature",
                       text: "Draw it once on the trackpad or type it, then place it on any PDF.")
            Well(padding: 0) {
                VStack(spacing: 0) {
                    row("Signature", initials: false)
                    WellDivider()
                    row("Initials", initials: true)
                }
            }
            .frame(maxWidth: 420)
            Note("Saved in your login Keychain on this Mac. Stitch asks for Touch ID or your password before using them.")
        }
        .sheet(item: $pad) { pad in
            SignaturePad(initials: pad.initials, suggestedName: onboarding.suggestedName) { result in
                if let result { onboarding.saveSignature(result, initials: pad.initials) }
                self.pad = nil
            }
        }
    }

    private func row(_ title: String, initials: Bool) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 13))
            Spacer(minLength: 6)
            if let made = onboarding.made(initials: initials) {
                SignaturePreview(signature: made).frame(width: 140, height: 44)
                Button("Redo…") { pad = Pad(initials: initials) }
                    .buttonStyle(SecondaryButtonStyle(fullWidth: false))
            } else if onboarding.canMakeSignature(initials: initials) {
                Button("Create…") { pad = Pad(initials: initials) }
                    .buttonStyle(SecondaryButtonStyle(fullWidth: false))
            } else {
                if store.problem == nil {
                    Label("Already saved", systemImage: "lock.fill").font(.system(size: 12)).foregroundStyle(.secondary)
                } else {
                    Text("Couldn't read the Keychain").font(.system(size: 12)).foregroundStyle(.orange)
                }
                Button("Open Settings…") { SettingsOpener.open(tab: .signatures) }.buttonStyle(LinkButtonStyle())
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 56)
    }
}

private struct MenuBarStep: View {
    let controller: StartWindowController
    let documents: DocumentController
    @Environment(Preferences.self) private var prefs
    @State private var openAtLogin = LoginItem.isEnabled
    @State private var loginError: String?
    @State private var notifications: UNAuthorizationStatus?

    var body: some View {
        VStack(spacing: 0) {
            StepHeader(title: "Stitch is in your menu bar too",
                       text: "Drop files on this icon from any app to merge or convert them, then drag the result into a browser.") {
                MenuBarPicture()
            }
            Well(padding: 0) {
                VStack(spacing: 0) {
                    SettingRow(symbol: "folder", title: "Save to") {
                        FolderMenu(current: prefs.saveFolder,
                                   onPick: { prefs.saveFolder = $0 ?? Preferences.downloads },
                                   onChoose: { controller.chooseSaveFolder() })
                    }
                    WellDivider()
                    OptionRow(symbol: "power", title: "Open at login", caption: loginError, isOn: loginBinding)
                    WellDivider()
                    SettingRow(symbol: "bell", title: "Tell me when a file is ready") { notificationControl }
                    WellDivider()
                    SettingRow(symbol: "doc.richtext", title: "Word, PowerPoint & Excel") {
                        if OfficeConverter.isInstalled {
                            Label("LibreOffice ready", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        } else {
                            Link("Get LibreOffice (free)", destination: OfficeConverter.installHelpURL)
                                .font(.system(size: 12))
                        }
                    }
                }
            }
            .frame(maxWidth: 420)
            Button("Show Me the Menu Bar Panel") { documents.model.panel?.open() }
                .buttonStyle(LinkButtonStyle())
                .padding(.top, 14)
        }
        .task { notifications = await Notifier.shared.status() }
        // Back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { notifications = await Notifier.shared.status() }
        }
    }

    @ViewBuilder private var notificationControl: some View {
        switch notifications {
        case nil: EmptyView()
        case .notDetermined:
            Button("Allow…") {
                Task {
                    await Notifier.shared.askPermission()
                    notifications = await Notifier.shared.status()
                }
            }
            .buttonStyle(SecondaryButtonStyle(height: 24, fullWidth: false))
        case .denied:
            Button("Turn On in System Settings…") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
            }
            .buttonStyle(LinkButtonStyle())
        default:
            Label("On", systemImage: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private var loginBinding: Binding<Bool> {
        Binding {
            openAtLogin
        } set: { enabled in
            do {
                try LoginItem.setEnabled(enabled)
                openAtLogin = enabled
                loginError = nil
            } catch {
                openAtLogin = LoginItem.isEnabled
                loginError = "Couldn't change it: install Stitch in Applications first"
            }
        }
    }
}

/// The right end of a menu bar, with Stitch's icon picked out.
private struct MenuBarPicture: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: MenuBarIcon.normal)
                .renderingMode(.template)
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            Group {
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                Image(systemName: "switch.2")
            }
            .font(.system(size: 14))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(Theme.cell, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}
