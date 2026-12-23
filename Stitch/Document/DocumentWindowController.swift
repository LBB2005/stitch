import AppKit
import Observation
import PDFKit
import SwiftUI

/// What the SwiftUI part of a document window shows on top of the PDF.
@MainActor
@Observable
final class DocumentUI {
    struct Toast: Equatable {
        var text: String
        var reveal: URL?
        var id = UUID()
    }

    enum Banner: Hashable {
        case xfa, digitallySigned, scan, message(String)

        var text: String {
            switch self {
            case .xfa: "This form uses XFA, which Stitch can't fill. You can still add text boxes, dates and signatures."
            case .digitallySigned: "This PDF is digitally signed. Saving a changed copy makes that digital signature invalid."
            case .scan: "This page is a scan, so it has no text to edit. Use a text box with a white background to cover and retype: Save Copy removes what's under it."
            case .message(let s): s
            }
        }

        var isWarning: Bool {
            switch self {
            case .xfa, .digitallySigned: true
            default: false
            }
        }
    }

    /// What's selected on the page, for the sidebar's selection card.
    enum Selection: Equatable {
        case text(TextBox)
        case signing(Overlay)
    }

    var toast: Toast?
    var banners: [Banner] = []
    var selection: Selection?
    var tool: StitchPDFView.Tool = .select
    var isSaving = false
    var isDirty = false

    // The sidebar (one per window).
    var panel: SidebarPanel = .pages
    var isFolded = false
    var currentPage = 0
    var todo: [TodoItem] = []
    /// What Fill My Info would do, for the My Info panel.
    var fieldMatches: [AutoFill.FieldMatch] = []
    var addressIndex = 0
    /// Touch ID passed in this window: the Sign and My Info panels show their contents. Without the grace
    /// setting it lasts while the window is in front; with it, until the grace period runs out.
    var revealed = false
    /// Locks the panels again when the grace period ends.
    @ObservationIgnored var relock: Task<Void, Never>?
    var find = FindState()
    /// The Ask AI panel.
    var ai = AIState()
    /// Form fields typed into directly (PDFKit's own editing; not undo steps).
    var typedFields = 0
    var hasFormFields = false
    /// The pages the viewer shows, by slot: the plan its working copy was built with. Trails `EditSession.plan`
    /// from a page action until the rebuilt document arrives.
    var shownPlan = PagePlan(slots: [])
    /// The Pages panel's Edit mode, and the pages selected in it (slot ids).
    var editingPages = false
    var pageSelection: Set<UUID> = []
    /// The last page clicked without ⇧: where a ⇧-click range starts.
    @ObservationIgnored var pageAnchor: UUID?
    /// Pages being dragged to a new place in Edit mode (empty when none), the page the drag is over, and the gap
    /// they'd land in.
    var draggingPages: Set<UUID> = []
    var pageDragOver: UUID?
    var pageDrop: PageDrop?
    /// Names the drag in progress, so only that drag's drop moves pages.
    @ObservationIgnored var pageDragToken: String?

    struct PageDrop: Equatable {
        var target: UUID
        var before: Bool
    }

    var selectedTextBox: TextBox? {
        if case .text(let box) = selection { return box }
        return nil
    }

    var todoLeft: Int { todo.filter { !$0.done }.count }
    var hasWarning: Bool { banners.contains(where: \.isWarning) }
}

/// One PDF in a tab: the window, its toolbar, the viewer and the edit session. Opened from the empty
/// Stitch window, it takes over that same window (`window:`); closing the last document hands the window
/// back to the start canvas instead of closing it.
@MainActor
final class DocumentWindowController: NSWindowController, NSWindowDelegate {
    static let tabbingID = "StitchDocument"

    let session: EditSession
    let pdfView = StitchPDFView()
    let ui = DocumentUI()
    let prefs: Preferences
    private(set) weak var documents: DocumentController?
    private var baselineForm: [String: String] = [:]
    /// Every form value the viewer has shown (field name → value), kept across whole-document swaps: a value
    /// typed on a page that's deleted is still here when Undo brings the page back.
    var typedForm: [String: String] = [:]
    /// An Extract is being written: a second one is ignored until it's done.
    private var isExtracting = false
    /// History's cursor when the viewer last got its pages: going back (or forward) there gives the plan it shows.
    private var shownPosition = 0
    /// History was just walked back to the pages shown; that walk's own rebuild failing needs no second message.
    private var rolledBack = false
    private var toolbarDelegate: DocumentToolbar?
    /// The white boxes as Ask AI last knew them: when they change, answers from before may quote covered text.
    private var aiCovers: [Int: [CGRect]] = [:]
    private var toastTask: Task<Void, Never>?
    private var closeConfirmed = false
    /// Callers waiting on the save in progress (quit, close).
    private var saveWaiters: [(Bool) -> Void] = []
    private var formObserver: NSObjectProtocol?
    private var pageObserver: NSObjectProtocol?
    private(set) var split: DocumentSplitController?
    let thumbnails = PageThumbnails()
    /// The overlays as the thumbnails last saw them, to redraw only pages that changed.
    var thumbnailOverlays: [Overlay] = []
    var findTask: Task<Void, Never>?
    /// The Ask AI request in progress.
    var aiTask: Task<Void, Never>?
    /// Form fields Fill My Info (or a dropped detail) set, so History doesn't count them as typed.
    var filledFields: Set<String> = []
    /// The Combine panel's merge or convert, made when first used.
    var combineJob: MergeJob?

    init(session: EditSession, prefs: Preferences, documents: DocumentController, window existing: NSWindow? = nil) {
        self.session = session
        self.prefs = prefs
        self.documents = documents
        let window = existing ?? NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 1000),
                                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                          backing: .buffered, defer: false)
        let keptFrame = existing?.frame
        window.tabbingMode = .preferred
        window.tabbingIdentifier = Self.tabbingID
        window.isRestorable = false
        window.title = session.name
        window.representedURL = session.original
        window.subtitle = session.pageCount == 1 ? "1 page" : "\(session.pageCount) pages"
        // The toolbar shows the name itself (click it to rename); tabs and the Window menu still use `title`.
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 600, height: 420)
        window.titlebarSeparatorStyle = .automatic
        super.init(window: window)
        window.delegate = self

        pdfView.session = session
        ui.shownPlan = session.plan
        if let doc = PDFDocument(url: session.workingCopy) {
            if doc.isLocked, let pw = session.password { doc.unlock(withPassword: pw) }
            pdfView.document = doc
            baselineForm = FormBridge.values(in: doc)
        }
        pdfView.syncOverlays()
        shownPosition = session.history.cursor
        wireCallbacks()

        let toolbar = DocumentToolbar(controller: self)
        toolbarDelegate = toolbar
        window.toolbar = toolbar.toolbar
        window.toolbarStyle = .unifiedCompact

        thumbnails.pdfView = pdfView
        thumbnailOverlays = session.overlays
        let split = DocumentSplitController(controller: self)
        split.animateIn = existing != nil
        self.split = split
        window.contentViewController = split
        if let keptFrame {
            window.setFrame(keptFrame, display: false)
        } else {
            window.setContentSize(NSSize(width: 1180, height: 1000))
        }
        // Typing in the PDF's own form fields: keep the edited dot current.
        formObserver = NotificationCenter.default.addObserver(forName: NSControl.textDidEndEditingNotification, object: nil,
                                                              queue: .main) { [weak self] note in
            let field = note.object as? NSView
            MainActor.assumeIsolated {
                guard let self, let field, field.window === self.window, field.isDescendant(of: self.pdfView) else { return }
                self.formFieldEdited(field)
            }
        }
        pageObserver = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: pdfView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let page = self.pdfView.currentPageIndex
                if self.ui.currentPage != page { self.ui.currentPage = page }
            }
        }
        if session.flags.contains(.xfa) { ui.banners.append(.xfa) }
        if session.flags.contains(.digitallySigned) { ui.banners.append(.digitallySigned) }
        ui.hasFormFields = hasFormFields
        refreshTodo()
        refreshFieldMatches()
        ui.panel = ui.todoLeft > 0 || !ui.banners.isEmpty ? .todo : .pages
        startReadingText()
    }

    required init?(coder: NSCoder) { nil }

    private func wireCallbacks() {
        pdfView.onExplainSelection = { [weak self] in
            guard let self else { return }
            showPanel(.ai)
            explainSelection()
        }
        // Undo and redo move History after the change itself is made: "Edited" is judged again once they have.
        session.onHistoryChanged = { [weak self] in self?.refreshDirty() }
        session.onOverlaysChanged = { [weak self] in
            guard let self else { return }
            refreshSelection()
            refreshDirty()
            let covers = AIPages.covers(in: session.overlays)
            if covers != aiCovers {
                aiCovers = covers
                ui.ai.coversChanged()
                // A comparison with this PDF in another tab may quote what's now covered too.
                for tab in documents?.windows ?? [] where tab !== self { tab.ui.ai.otherCoversChanged(session.original) }
            }
            // After a page action the overlays already sit on their new pages, but the viewer still shows the
            // old ones: drawing them now would put them on the wrong page. The swap draws them.
            guard !pagesPending else { return }
            pdfView.syncOverlays()
            overlaysChangedForSidebar()
        }
        session.onWorkingCopyChanged = { [weak self] url, pages in
            guard let self, let doc = PDFDocument(url: url) else { return }
            // Working copies of a password-protected PDF keep its password.
            if doc.isLocked, let pw = session.password { doc.unlock(withPassword: pw) }
            let form = currentForm()
            pdfView.replacePages(pages, from: doc, form: form)
            ui.ai.pagesEdited()
            tellComparisonsPagesChanged()
            refreshDirty()
            thumbnails.invalidate(slots: Set(pages.compactMap { ui.shownPlan.slot(at: $0)?.id }))
            refreshTodo()
            refreshFind()
        }
        session.onPagesChanged = { [weak self] url in self?.swapInPages(url) }
        pdfView.editsHeld = { [weak self] in self?.pagesPending ?? false }
        pdfView.onHeld = { [weak self] in _ = self?.refusedWhilePagesPending() }
        session.onError = { [weak self] in self?.rebuildFailed($0) }
        session.onOverflow = { [weak self] in self?.showToast("The new text is longer and now overlaps other content") }
        pdfView.onSelectionChanged = { [weak self] _ in self?.refreshSelection() }
        pdfView.onToolChanged = { [weak self] tool in
            self?.ui.tool = tool
            self?.toolbarDelegate?.refresh()
        }
        pdfView.onMessage = { [weak self] message in
            self?.showBanner(.scan)
            self?.showToast(message)
        }
        pdfView.onPlaceTextBox = { [weak self] page, point in self?.placeTextBox(page: page, at: point) }
        pdfView.onPlaceItem = { [weak self] item, page, point in self?.place(item, page: page, at: point) }
        pdfView.placeSize = { [weak self] item in self?.naturalSize(of: item) }
        pdfView.placeTarget = { [weak self] item, page, point in self?.spot(for: item, page: page, at: point) }
    }

    private func refreshSelection() {
        let selection: DocumentUI.Selection? = pdfView.selectedID.flatMap { session.overlay($0) }.map { ov in
            if let box = ov.textBox { return .text(box) }
            return .signing(ov)
        }
        if ui.selection != selection { ui.selection = selection }
    }

    /// Typing in one of the PDF's own form fields ended: "Edited", To-Do and the field matches follow, and the
    /// page's thumbnail is drawn again, since it shows what was typed.
    func formFieldEdited(_ field: NSView) {
        refreshDirty()
        refreshTodo()
        refreshFieldMatches()
        let center = pdfView.convert(NSPoint(x: field.bounds.midX, y: field.bounds.midY), from: field)
        if let page = pdfView.page(for: center, nearest: true), let index = pdfView.document?.index(for: page),
           let slot = ui.shownPlan.slot(at: index)?.id {
            thumbnails.invalidate(slots: [slot])
        }
    }

    func refreshDirty() {
        let changes = formChanges()
        let dirty = session.hasUnsavedChanges(currentForm: changes)
        let typed = Set(changes.keys).subtracting(filledFields).count
        if ui.typedFields != typed { ui.typedFields = typed }
        let changed = ui.isDirty != dirty
        ui.isDirty = dirty
        window?.isDocumentEdited = dirty
        if changed { toolbarDelegate?.refreshTitle() }
        documents?.objectWillChangeForCommands()
    }

    func currentForm() -> [String: String] {
        pdfView.document.map(FormBridge.values) ?? [:]
    }

    /// Form values that differ from the original: what the viewer shows, plus values typed on pages that are
    /// deleted for now (`SaveCopy` skips fields it can't find, so those don't reach a saved file).
    private func formChanges() -> [String: String] {
        FormBridge.changes(typedForm.merging(currentForm()) { $1 }, from: baselineForm)
    }

    /// Pulls typed form values from the viewer into the session.
    private func captureForm() {
        session.setFormValues(formChanges())
    }

    // MARK: rearranged pages

    /// A page action changed the plan and its rebuilt document hasn't arrived yet.
    var pagesPending: Bool { session.plan != ui.shownPlan }

    /// Until the rearranged pages arrive, the viewer's page numbers aren't the session's, so nothing new is put on
    /// a page or edited there: says so and returns true.
    func refusedWhilePagesPending() -> Bool {
        guard pagesPending else { return false }
        showToast("One moment: the pages are still being rearranged")
        return true
    }

    /// Swaps in a working copy whose pages were rearranged: typed form values carried over, the overlays
    /// drawn on their new pages, and the viewer kept on the page it showed (or the one after it, if that's gone).
    private func swapInPages(_ url: URL) {
        guard let doc = PDFDocument(url: url) else { return rebuildFailed("the rearranged pages couldn't be opened") }
        if doc.isLocked, let pw = session.password { doc.unlock(withPassword: pw) }
        typedForm.merge(currentForm()) { $1 }
        let changes = FormBridge.changes(typedForm, from: baselineForm)
        for i in 0..<doc.pageCount {
            if let page = doc.page(at: i) { FormBridge.apply(changes, to: page) }
        }
        rolledBack = false
        let old = ui.shownPlan
        let next = session.plan
        let target = Self.page(following: old.slot(at: pdfView.currentPageIndex)?.id, from: old, to: next)
        ui.shownPlan = next
        shownPosition = session.history.cursor
        pdfView.show(doc, keepPosition: true, onPage: target)
        ui.ai.viewerShows(doc)
        tellComparisonsPagesChanged()
        pdfView.remapLastClick { Self.page(following: old.slot(at: $0)?.id, exactly: true, from: old, to: next) }
        thumbnailOverlays = session.overlays
        thumbnails.invalidateAll()
        window?.subtitle = next.slots.count == 1 ? "1 page" : "\(next.slots.count) pages"
        toolbarDelegate?.refreshTitle()
        ui.hasFormFields = hasFormFields
        refreshSelection()
        refreshDirty()
        refreshTodo()
        refreshFind()
        refreshFieldMatches()
    }

    /// Where a slot shown in `old` is in `next`; if it's gone, the nearest page after it that's left (else
    /// before), or nil when `exactly`.
    static func page(following id: UUID?, exactly: Bool = false, from old: PagePlan, to next: PagePlan) -> Int? {
        guard let id, let at = old.index(of: id) else { return nil }
        let order = [at] + (exactly ? [] : (1..<max(old.slots.count, 1)).flatMap { [at + $0, at - $0] })
        return order.lazy.compactMap { old.slot(at: $0).flatMap { next.index(of: $0.id) } }.first
    }

    /// A rebuild failed. With page changes pending, the overlays sit on pages the viewer doesn't show, so History
    /// is walked back (or forward) to where the viewer last got its pages, which puts the plan it shows back.
    private func rebuildFailed(_ message: String) {
        let quiet = rolledBack
        rolledBack = false
        guard pagesPending else {
            if !quiet { showToast("Couldn't apply the edit: \(message)") }
            return
        }
        let history = session.history
        let back = history.cursor > shownPosition
        let what = history.cursor < shownPosition ? "undo that"
            : history.applied.last?.kind == .pages ? "rearrange the pages" : "apply the edit"
        let moved = returnToShownPages(back: back)
        rolledBack = moved
        if !pagesPending {
            showToast("Couldn't \(what), so it was \(back ? "undone" : "redone"): \(message)")
        } else if !quiet || moved {
            // History no longer reaches the pages shown (a change was made after undoing past them).
            showToast("Couldn't \(what): \(message)")
        }
    }

    /// Undoes (or redoes) toward `shownPosition` while the plan differs from the one shown. Moves one way only,
    /// at most once per History entry, so it always ends. Returns whether it moved at all.
    private func returnToShownPages(back: Bool) -> Bool {
        let undo = session.undoManager
        var moved = false
        for _ in 0...session.history.entries.count where pagesPending {
            let before = session.history.cursor
            if back {
                guard before > shownPosition, undo.canUndo else { break }
                undo.undo()
            } else {
                guard before < shownPosition, undo.canRedo else { break }
                undo.redo()
            }
            guard session.history.cursor != before else { break }
            moved = true
        }
        return moved
    }

    // MARK: messages

    func showToast(_ text: String, reveal: URL? = nil) {
        ui.toast = DocumentUI.Toast(text: text, reveal: reveal)
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(reveal == nil ? 4 : 7))
            guard !Task.isCancelled else { return }
            self?.ui.toast = nil
        }
    }

    func showBanner(_ banner: DocumentUI.Banner) {
        if !ui.banners.contains(banner) { ui.banners.append(banner) }
        refreshTodo()
    }

    func dismissBanner(_ banner: DocumentUI.Banner) {
        ui.banners.removeAll { $0 == banner }
    }

    // MARK: view

    func zoomIn() { pdfView.zoomIn(nil) }
    func zoomOut() { pdfView.zoomOut(nil) }
    func actualSize() {
        pdfView.autoScales = false
        pdfView.scaleFactor = 1
    }
    func fitWidth() {
        pdfView.autoScales = true
    }

    // MARK: tools

    func toggleEditText() {
        pdfView.commitEditing()
        pdfView.tool = pdfView.tool == .editText ? .select : .editText
    }

    func startTextBox() {
        pdfView.commitEditing()
        pdfView.tool = .textBox
        showToast("Click where the text should go")
    }

    func placeTextBox(page: Int, at point: CGPoint, text: String = "", select edit: Bool = true) {
        guard !refusedWhilePagesPending(), let pdfPage = pdfView.document?.page(at: page) else { return }
        var box = TextBox(text: text)
        box.fontSize = 12
        let rotation = pdfPage.rotation
        let size = PageGeometry.userSize(ofUpright: box.naturalSize, rotation: rotation)
        // The click is where the first line starts: the box's left edge as the page is shown, a quarter of the way
        // down. Shown turned 90°, the box's top is its user-space left (minX); turned 270°, its right (maxX).
        let rect: CGRect = switch PageGeometry.normalized(rotation) {
        case 90: CGRect(x: point.x - size.width * 0.25, y: point.y, width: size.width, height: size.height)
        case 180: CGRect(x: point.x - size.width, y: point.y - size.height * 0.25, width: size.width, height: size.height)
        case 270: CGRect(x: point.x - size.width * 0.75, y: point.y - size.height, width: size.width, height: size.height)
        default: CGRect(x: point.x, y: point.y - size.height * 0.75, width: size.width, height: size.height)
        }
        let overlay = Overlay(page: page, rect: rect, rotation: rotation, kind: .text(box))
        session.addDraft(overlay)
        pdfView.select(overlay.id)
        if edit { pdfView.beginEditing(overlay, isNew: true) }
    }

    /// Drops a text box with this text where you last clicked (or mid-page) and selects it.
    func insertText(_ text: String, actionName: String) {
        guard !refusedWhilePagesPending() else { return }
        let box = TextBox(text: text)
        guard let spot = pdfView.placement(upright: box.naturalSize) else { return }
        let overlay = Overlay(page: spot.page, rect: spot.rect, rotation: spot.rotation, kind: .text(box))
        session.add(overlay, actionName: actionName)
        pdfView.select(overlay.id)
    }

    func insertDate() {
        place(.date)
    }

    var formattedDate: String { prefs.formattedDate() }

    func updateSelectedTextBox(_ change: (inout TextBox) -> Void) {
        // Keeping its corner in place goes through the viewer's page, which must be the session's.
        guard !refusedWhilePagesPending(), let id = pdfView.selectedID, var ov = session.overlay(id), var box = ov.textBox else { return }
        let before = PageGeometry.uprightSize(of: ov.rect, rotation: ov.rotation)
        change(&box)
        ov.kind = .text(box)
        let after = box.naturalSize
        // Keep the top-left corner (as shown) where it is.
        if let r = pdfView.viewRect(ov.rect, page: ov.page), let page = pdfView.document?.page(at: ov.page) {
            let s = pdfView.scaleFactor
            let view = NSRect(x: r.minX, y: r.maxY - after.height * s, width: after.width * s, height: after.height * s)
            ov.rect = pdfView.convert(view, to: page)
        } else {
            ov.rect.size = PageGeometry.userSize(ofUpright: after, rotation: ov.rotation)
            _ = before
        }
        session.update(ov, actionName: "Format Text")
    }

    func deleteSelection() {
        if let id = pdfView.selectedID { session.remove(id) }
    }

    // MARK: signing

    func placeSignature(initials: Bool) {
        place(initials ? .initials : .signature)
    }

    /// What runs once the signature pad on screen saves (see `createSignature`).
    private(set) var afterSignature: (@MainActor () -> Void)?

    /// Makes a new default signature or initials. Replacing a saved one asks for Touch ID first. `then` runs once
    /// the new one is saved: whatever was waiting for it (a To-Do spot, a click on the page, Initial All).
    func createSignature(initials: Bool, then: (@MainActor () -> Void)? = nil) {
        let saved = initials ? SignatureStore.shared.initials : SignatureStore.shared.signature
        guard saved != nil else { return presentSignaturePad(initials: initials, then: then) }
        Task {
            guard await reveal(initials ? "change your initials" : "change your signature") else { return }
            presentSignaturePad(initials: initials, then: then)
        }
    }

    /// Saves another signature (or initials) alongside the ones you have; the first one is the default.
    func addSignature(initials: Bool) {
        presentSignaturePad(initials: initials, then: nil, adding: true)
    }

    func makeDefaultSignature(at index: Int, initials: Bool) {
        Task {
            guard await reveal(initials ? "change your initials" : "change your signature") else { return }
            do {
                try SignatureStore.shared.makeDefaultSignature(at: index, initials: initials)
                showToast(initials ? "Those are now your default initials" : "That's now your default signature")
            } catch {
                showToast("Couldn't save it in the Keychain: \(error.localizedDescription)")
            }
        }
    }

    /// Asks first (Touch ID alone isn't asked again within a few minutes of the last time).
    func deleteSignature(at index: Int, initials: Bool) {
        guard let window else { return }
        let question = SignatureStore.deleteQuestion(initials: initials)
        let alert = NSAlert()
        alert.messageText = question.title
        alert.informativeText = question.message
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                if response == .alertFirstButtonReturn { self?.removeSignature(at: index, initials: initials) }
            }
        }
    }

    private func removeSignature(at index: Int, initials: Bool) {
        Task {
            guard await reveal(initials ? "delete your initials" : "delete your signature") else { return }
            do {
                try SignatureStore.shared.removeSignature(at: index, initials: initials)
            } catch {
                showToast("Couldn't change the Keychain: \(error.localizedDescription)")
            }
        }
    }

    private func presentSignaturePad(initials: Bool, then: (@MainActor () -> Void)?, adding: Bool = false) {
        guard let window else { return }
        let host = NSHostingController(rootView: AnyView(EmptyView()))
        let name = ui.revealed ? SignatureStore.shared.profile.fullName : nil
        afterSignature = then
        let pad = SignaturePad(initials: initials, suggestedName: name) { [weak self, weak window, weak host] result in
            if let sheet = host?.view.window { window?.endSheet(sheet) }
            self?.signaturePadFinished(result, initials: initials, adding: adding)
        }
        host.rootView = AnyView(pad)
        let sheet = NSWindow(contentViewController: host)
        sheet.styleMask = [.titled]
        window.beginSheet(sheet)
    }

    /// The pad closed: saves what was made (nil: cancelled), then carries on with what was waiting for it.
    func signaturePadFinished(_ result: Signature?, initials: Bool, adding: Bool) {
        let then = afterSignature
        afterSignature = nil
        guard let result else { return }
        do {
            if adding {
                try SignatureStore.shared.addSignature(result, initials: initials)
            } else {
                try SignatureStore.shared.setSignature(result, initials: initials)
            }
        } catch {
            return showToast("Couldn't save it in the Keychain: \(error.localizedDescription)")
        }
        // No reveal here: making a signature mustn't unlock My Info. Placing asks for Touch ID.
        then?()
    }

    // MARK: my info

    func fillMatchingFields(address: Profile.Address?) {
        Task {
            guard await reveal("fill in your details") else { return }
            let profile = SignatureStore.shared.profile
            guard !profile.isEmpty else {
                showToast("Add your details first: Stitch → Settings → Your Info")
                return
            }
            let plan = AutoFill.plan(fields: textFields(), profile: profile, address: address).filter { !$0.alreadyFilled }
            var values: [String: String] = [:]
            for match in plan where values[match.field.name] == nil { values[match.field.name] = match.value }
            setFields(values, actionName: "Fill My Info",
                      summary: "Filled \(values.count) field\(values.count == 1 ? "" : "s") from My Info",
                      page: plan.count == 1 ? plan.first?.field.page : nil)
            showToast(values.isEmpty ? "No fields matched your info" : "Filled \(values.count) field\(values.count == 1 ? "" : "s") (highlighted)")
        }
    }

    var hasFormFields: Bool {
        guard let doc = pdfView.document else { return false }
        return (0..<doc.pageCount).contains { i in doc.page(at: i)?.annotations.contains(where: FormBridge.isWidget) ?? false }
    }

    func insertProfileItem(_ item: ProfileItem, address: Profile.Address?) {
        let addresses = SignatureStore.shared.profile.filledAddresses
        let index = item.isAddress ? address.flatMap { a in addresses.firstIndex { $0.id == a.id } } : nil
        place(.profile(item, index: index))
    }

    // MARK: saving

    var canSave: Bool { !ui.isSaving }

    /// `done` runs exactly once: true when the copy was written.
    func saveCopy(done: ((Bool) -> Void)? = nil) {
        save(exact: nil, done: done)
    }

    func saveCopyAs() {
        guard let window else { return }
        pdfView.commitEditing()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.directoryURL = session.original.deletingLastPathComponent()
        panel.nameFieldStringValue = SaveCopy.defaultBaseName(for: session.original, signed: session.isSigned) + ".pdf"
        panel.message = "Stitch saves a new file. The original is never changed."
        panel.prompt = "Save Copy"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { self?.save(exact: url, done: nil) }
        }
    }

    private func save(exact: URL?, done: ((Bool) -> Void)?) {
        guard !ui.isSaving else {
            // Already saving: wait for that one, then save again so the newest changes are in.
            saveWaiters.append { [weak self] _ in self?.save(exact: exact, done: done) ?? done?(false) }
            return
        }
        pdfView.commitEditing()
        captureForm()
        ui.isSaving = true
        let others = documents?.windows.filter { $0 !== self }.map(\.session) ?? []
        let request = session.saveRequest(fallbackFolder: prefs.saveFolder, exactDestination: exact,
                                          protected: others.map(\.original), protectedIDs: others.compactMap(\.originalID))
        // Editing goes on while the copy is written: only what the request holds is saved.
        let point = session.savePoint
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try SaveCopy.run(request) } }.value
            ui.isSaving = false
            defer {
                let waiters = saveWaiters
                saveWaiters = []
                let ok = (try? result.get()) != nil
                waiters.forEach { $0(ok) }
            }
            switch result {
            case .success(let outcome):
                session.didSave(to: outcome.url, fileID: outcome.fileID, at: point)
                filledFields = []
                baselineAfterSave()
                documents?.noteRecent(outcome.url)
                let name = outcome.url.lastPathComponent
                showToast(outcome.usedFallback ? "Couldn't write next to the original, so saved \(name) in \(FileManager.default.displayName(atPath: outcome.url.deletingLastPathComponent().path))"
                                               : "Saved \(name)", reveal: outcome.url)
                done?(true)
            case .failure(let error):
                showToast(error.localizedDescription)
                done?(false)
            }
        }
    }

    /// Writes the pages (slot ids) to a new PDF in the save folder and opens it in a new tab. The document itself
    /// isn't changed: no History entry, nothing unsaved.
    func extractPages(_ ids: Set<UUID>) {
        let chosen = session.plan.slots.indices.filter { ids.contains(session.plan.slots[$0].id) }
        guard !chosen.isEmpty, !isExtracting, !refusedWhilePagesPending() else { return }
        isExtracting = true
        pdfView.commitEditing()
        let values = formChanges()
        let folder = prefs.saveFolder
        let base = OutputNaming.extractBaseName(original: session.original, displayPages: chosen)
        let destination = OutputNaming.uniqueURL(in: folder, base: base, ext: "pdf")
        let others = documents?.windows.filter { $0 !== self }.map(\.session) ?? []
        let request = session.extractRequest(Set(chosen.map { session.plan.slots[$0].id }), formValues: values,
                                             to: destination, protected: others.map(\.original),
                                             protectedIDs: others.compactMap(\.originalID))
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try SaveCopy.run(request) } }.value
            isExtracting = false
            switch result {
            case .success(let outcome):
                documents?.noteRecent(outcome.url)
                documents?.open(outcome.url)
                showToast("Extracted to \(FileManager.default.displayName(atPath: folder.path))", reveal: outcome.url)
            case .failure(let error):
                showToast("Couldn't extract the pages: \(error.localizedDescription)")
            }
        }
    }

    private func baselineAfterSave() {
        refreshDirty()
    }

    // MARK: name, search, tabs

    /// Renames the file itself (from the toolbar title). Its contents are never touched; an existing
    /// file with that name is never replaced. Returns false (and says why) when it didn't happen.
    func rename(to typed: String) -> Bool {
        let old = session.original
        let ext = old.pathExtension
        guard let base = FileRename.baseName(typed, extension: ext) else {
            showToast("A file name needs at least one letter or number")
            return false
        }
        let new = old.deletingLastPathComponent().appendingPathComponent(ext.isEmpty ? base : "\(base).\(ext)")
        guard new.lastPathComponent != old.lastPathComponent else { return true }
        let fm = FileManager.default
        let caseOnly = new.lastPathComponent.lowercased() == old.lastPathComponent.lowercased()
        if fm.fileExists(atPath: new.path), !caseOnly {
            showToast("There's already a file named “\(new.lastPathComponent)” in that folder")
            return false
        }
        do {
            if caseOnly {
                // Case-insensitive volumes see the new name as the same file: go through a temporary name.
                let temp = old.deletingLastPathComponent().appendingPathComponent(".stitch-rename-\(UUID().uuidString)")
                try fm.moveItem(at: old, to: temp)
                do { try fm.moveItem(at: temp, to: new) } catch {
                    try? fm.moveItem(at: temp, to: old)
                    throw error
                }
            } else {
                try fm.moveItem(at: old, to: new)
            }
        } catch {
            showToast("Couldn't rename it: \(error.localizedDescription)")
            return false
        }
        session.moved(to: new)
        // A comparison open in another tab keeps watching this PDF under its new name.
        for tab in documents?.windows ?? [] where tab !== self { tab.ui.ai.otherPDFMoved(from: old, to: new) }
        window?.title = new.lastPathComponent
        window?.representedURL = new
        toolbarDelegate?.refreshTitle()
        documents?.renamed(from: old, to: new)
        showToast("Renamed to \(new.lastPathComponent)", reveal: new)
        return true
    }

    /// Puts the toolbar title into rename mode (⌘K → Rename).
    func beginRename() {
        toolbarDelegate?.beginRename()
    }

    func showSearch() {
        documents?.showCommandBar(over: window)
    }

    /// The tab bar's + (and ⌘T): a new tab on the start canvas.
    override func newWindowForTab(_ sender: Any?) {
        documents?.newTab()
    }

    // MARK: window

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        pdfView.commitEditing()
        captureForm()
        // Closing tears down the work folder the save is reading from, and the save may cover the changes we'd
        // ask about: wait for it, then try again (asking only if something is still unsaved).
        if ui.isSaving {
            saveWaiters.append { [weak sender] _ in sender?.performClose(nil) }
            return false
        }
        refreshDirty()
        guard ui.isDirty, !closeConfirmed else { return !handBackToStart(sender) }
        let alert = NSAlert()
        alert.messageText = "Save a copy of your changes to “\(session.name)”?"
        alert.informativeText = "The original stays as it is either way."
        alert.addButton(withTitle: "Save Copy")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save")
        alert.beginSheetModal(for: sender) { [weak self] response in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch response {
                case .alertFirstButtonReturn:
                    self.saveCopy { ok in
                        guard ok else { return }
                        // Anything changed while the copy was written isn't in it: closing asks again.
                        self.refreshDirty()
                        if !self.ui.isDirty { self.closeConfirmed = true }
                        sender.performClose(nil)
                    }
                case .alertThirdButtonReturn:
                    self.closeConfirmed = true
                    if self.ui.isSaving {
                        // The window is held by this controller already: nothing to weaken here.
                        self.saveWaiters.append { _ in sender.performClose(nil) }
                    } else {
                        sender.performClose(nil)
                    }
                default:
                    break
                }
            }
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        tearDown()
    }

    /// The last document closing: the window stays, back on the empty start canvas.
    private func handBackToStart(_ window: NSWindow) -> Bool {
        guard let documents, documents.windows.count == 1, documents.windows.first === self,
              (window.tabbedWindows?.count ?? 1) <= 1 else { return false }
        tearDown()
        window.delegate = nil
        window.isDocumentEdited = false
        self.window = nil
        documents.returnToStart(window)
        return true
    }

    private func tearDown() {
        combineJob?.cancel()
        session.close()
        if let formObserver { NotificationCenter.default.removeObserver(formObserver) }
        if let pageObserver { NotificationCenter.default.removeObserver(pageObserver) }
        findTask?.cancel()
        aiTask?.cancel()
        // The SwiftUI content and toolbar hold this controller; let go of them so the tab is freed.
        toolbarDelegate?.invalidate()
        window?.toolbar = nil
        window?.contentViewController = nil
        split = nil
        pdfView.document = nil
        documents?.windowClosed(self)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        documents?.current = self
    }

    func windowDidResignKey(_ notification: Notification) {
        // The Sign and My Info panels hide their contents again until the next Touch ID.
        if BiometricGate.graceSeconds == 0 { ui.revealed = false }
    }

    func windowDidResize(_ notification: Notification) {
        guard let window else { return }
        split?.autoFold(width: window.frame.width)
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        session.undoManager
    }

    /// For quitting: true when there's something unsaved.
    var needsSaving: Bool {
        pdfView.commitEditing()
        captureForm()
        refreshDirty()
        return ui.isDirty
    }
}
