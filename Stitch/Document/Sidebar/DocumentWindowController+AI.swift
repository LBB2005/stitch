import AppKit
import PDFKit

/// The Ask AI panel's state: what was asked, the answer as it streams in, and what was sent.
struct AIState {
    enum Phase: Equatable {
        case idle
        /// Reading the pages, then waiting for the first words.
        case running
        case done
        /// Stopped with Stop: whatever had come in stays.
        case stopped
        case failed(String)
    }

    var phase: Phase = .idle
    var request: AIAnalysis.Request?
    var answer = ""
    var question = ""
    /// Bumped to put the cursor in the question field (⌘7, Ask AI About These Pages).
    var focus = 0
    var sent: AIAnalysis.Prepared?
    /// Claude Code isn't installed where Stitch looks.
    var cliMissing = false
    /// Pages in the document when the answer was asked for, so citations past the end aren't links.
    var pageCount = 0
    /// Which run the panel is showing. A run that was stopped or replaced may still be finishing; it only
    /// touches the panel while this is still its id (asking the same thing again must not be undone by it).
    var runID = UUID()
    /// The answer shown was kept from an earlier ask, not just asked.
    var fromEarlier = false
    /// The pages to ask about (1-based, as the viewer numbers them), chosen in the Pages panel; nil for all.
    var scope: [Int]?
    /// The document `scope` was chosen in.
    private weak var scopeDocument: AnyObject?
    /// The other PDF the answer shown compares with (its original file); a follow-up on it sends it along too.
    private(set) var comparedWith: URL?
    /// While scanned pages are being read with OCR: "Reading scanned page 2 of 5…".
    var scanStatus: String?
    /// The pages were rearranged or edited after the answer shown was asked for: its page numbers may be off.
    private(set) var stale = false
    /// The document the answer shown is about (weak, so a new document can't match a freed one's address).
    private weak var aboutDocument: AnyObject?

    /// Pages "(p. N)" can link to: none once the answer is stale.
    var linkedPageCount: Int { stale ? 0 : pageCount }
    /// Finished answers, so asking the same thing again shows them at once instead of running Claude again.
    private var kept: [KeptKey: Kept] = [:]

    private struct KeptKey: Hashable {
        let request: AIAnalysis.Request
        let scope: [Int]?
    }

    /// The model the answer shown was asked of ("" for Claude Code's default).
    private var model = ""
    /// The pages the answer shown was asked about (nil: all), as `scope` was when it was asked.
    private var answerScope: [Int]?

    /// Counts answers kept, so the earlier ones list newest first.
    private var keptCount = 0

    private struct Kept {
        let answer: String
        let model: String
        let sent: AIAnalysis.Prepared?
        let pageCount: Int
        /// The document the viewer showed. Rearranging or editing pages puts a new one in the viewer, so an
        /// answer about the old pages isn't reused; weak, so a new document can't match a freed one's address.
        weak var document: AnyObject?
        /// When it was kept: higher is newer.
        var order = 0
    }

    var isRunning: Bool { phase == .running }

    /// `request` is being answered now, about the pages chosen now.
    func isAsking(_ request: AIAnalysis.Request) -> Bool { isRunning && self.request == request && answerScope == scope }

    /// A new run: clears the answer; returns the run's id.
    @discardableResult
    mutating func start(_ request: AIAnalysis.Request, pageCount: Int, document: AnyObject? = nil,
                        model: String = "") -> UUID {
        runID = UUID()
        aboutDocument = document
        self.model = model
        answerScope = scope
        switch request {
        case .compare(let other): comparedWith = other
        case .followUp: break
        default: comparedWith = nil
        }
        stale = false
        otherStale = false
        answerBeforeCovers = false
        self.request = request
        answer = ""
        sent = nil
        scanStatus = nil
        phase = .running
        self.pageCount = pageCount
        fromEarlier = false
        return runID
    }

    /// What a typed question asks: a follow-up on the answer shown, once it has finished, or a question of its own.
    func request(forQuestion question: String) -> AIAnalysis.Request {
        guard phase == .done, !answerBeforeCovers, let request, !answer.isEmpty else { return .ask(question) }
        return .followUp(question, asked: request.title, answer: answer)
    }

    /// Keeps the finished answer for `document`.
    mutating func keep(document: AnyObject) {
        // Never a comparison or a follow-up on one: the other PDF can change unseen, or another be compared since.
        // Nor an answer asked before a white box was added: it may quote what's now covered. Nor What to do: it
        // depends on what's filled in and signed since, which the page text doesn't show.
        guard phase == .done, !stale, comparedWith == nil, !answerBeforeCovers, let request, request != .toDo,
              !answer.isEmpty else { return }
        kept = kept.filter { $0.value.document === document }
        keptCount += 1
        kept[KeptKey(request: request, scope: answerScope)] = Kept(answer: answer, model: model, sent: sent,
                                                                  pageCount: pageCount, document: document,
                                                                  order: keptCount)
    }

    /// An answer kept from earlier, to go back to.
    struct Earlier: Hashable {
        let request: AIAnalysis.Request
        /// The pages it was about (nil: all).
        let scope: [Int]?
    }

    /// Answers kept for `document` and `model`, newest first, less the one shown.
    func earlier(in document: AnyObject, model: String) -> [Earlier] {
        kept.filter { key, saved in
            // A comparison is always asked afresh (the other PDF can change), so it can't be gone back to.
            if case .compare = key.request { return false }
            let shown = phase == .done && key.request == request && key.scope == answerScope
            return !shown && saved.model == model && saved.document === document
        }
        .sorted { $0.value.order > $1.value.order }
        .map { Earlier(request: $0.key.request, scope: $0.key.scope) }
    }

    /// Shows an earlier answer, with the pages it was about chosen again.
    mutating func showEarlier(_ earlier: Earlier, document: AnyObject, model: String, pageCount: Int) -> Bool {
        let chosen = scope, chosenIn = scopeDocument
        choosePages(earlier.scope, of: document, pageCount: pageCount)
        if reuse(earlier.request, document: document, model: model, scope: scope) { return true }
        scope = chosen
        scopeDocument = chosenIn
        return false
    }

    /// Shows the answer kept for `request` if it was about this same document. A run still finishing stops
    /// touching the panel.
    mutating func reuse(_ request: AIAnalysis.Request, document: AnyObject, model: String = "",
                        scope: [Int]? = nil) -> Bool {
        // The other PDF of a comparison can change in its tab or on disk: compare afresh each time.
        if case .compare = request { return false }
        guard let saved = kept[KeptKey(request: request, scope: scope)], saved.model == model,
              let about = saved.document, about === document
        else { return false }
        runID = UUID()
        self.request = request
        answer = saved.answer
        sent = saved.sent
        pageCount = saved.pageCount
        phase = .done
        fromEarlier = true
        aboutDocument = about
        self.model = saved.model
        answerScope = scope
        // Nothing kept was about a comparison (see keep), so none comes back with it.
        comparedWith = nil
        stale = false
        otherStale = false
        cliMissing = false
        answerBeforeCovers = false
        return true
    }

    /// Text on the pages was edited (in place: the viewer keeps its document): answers kept so far are about
    /// the text before, and so is the one shown.
    mutating func pagesEdited() {
        kept.removeAll()
        if request != nil, phase != .idle { stale = true }
    }

    /// The other PDF of the comparison shown was edited or rearranged since: its "(other p. N)" may be off.
    private(set) var otherStale = false

    /// The PDF at `url` (an open tab's original) changed its pages.
    mutating func otherPDFChanged(_ url: URL) {
        guard phase != .idle, let comparedWith, request != nil else { return }
        if Self.sameFile(comparedWith, url) { otherStale = true }
    }

    /// The other PDF's file was renamed from `old` to `new`.
    mutating func otherPDFMoved(from old: URL, to new: URL) {
        if let comparedWith, Self.sameFile(comparedWith, old) { self.comparedWith = new }
    }

    /// The same file, however the path is written (symlinks such as /tmp → /private/tmp, "." and "..").
    static func sameFile(_ a: URL, _ b: URL) -> Bool { canonical(a) == canonical(b) }

    /// `url` with symlinks resolved: the whole path when the file is there, else its folder (a file renamed or
    /// deleted since still matches by where it was).
    static func canonical(_ url: URL) -> URL {
        let plain = url.standardizedFileURL
        if FileManager.default.fileExists(atPath: plain.path) { return plain.resolvingSymlinksInPath() }
        return plain.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(plain.lastPathComponent)
    }

    /// The white boxes changed: answers so far may quote what's now covered.
    mutating func coversChanged() {
        kept.removeAll()
        if request != nil, phase != .idle { answerBeforeCovers = true }
    }

    /// The PDF at `url` (another tab's original) changed its white boxes.
    mutating func otherCoversChanged(_ url: URL) {
        guard phase != .idle, request != nil, let comparedWith, Self.sameFile(comparedWith, url) else { return }
        answerBeforeCovers = true
    }

    /// The answer shown is from before the white boxes changed: it isn't sent back with a follow-up.
    private var answerBeforeCovers = false

    /// The last ask failed because Claude Code isn't signed in.
    var needsSignIn: Bool { phase == .failed(AIAnalysis.notSignedIn) }

    /// The pages a long PDF's answer left out, to ask the same about: those cut, less the first page sent when it
    /// alone was over the limit (asked about again, it would be cut again). Only for a finished answer about this
    /// PDF's pages (not a comparison, follow-up, explained passage or suggested name).
    var leftOut: [Int]? {
        // Once stale, the numbers cut are from before the pages changed.
        guard phase == .done, !stale, let sent, let request else { return nil }
        switch request {
        case .compare, .followUp, .explain, .suggestName: return nil
        default: break
        }
        let rest = sent.cutPages.filter { $0 != sent.sentPages.first }
        return rest.isEmpty ? nil : rest
    }

    /// Ask about only `pages` of `document` (nil, or every page: all of it).
    mutating func choosePages(_ pages: [Int]?, of document: AnyObject, pageCount: Int) {
        let chosen = pages.map { Array(Set($0)).sorted() }
        scope = chosen == nil || chosen?.isEmpty == true || chosen?.count == pageCount ? nil : chosen
        scopeDocument = scope == nil ? nil : document
    }

    /// The viewer now shows `document`: an answer about other pages is stale.
    mutating func viewerShows(_ document: AnyObject) {
        // The pages were rearranged: the chosen page numbers would now be other pages.
        // Weak: nil means the document chosen in was freed, so it isn't this one either.
        if scope != nil, (scopeDocument ?? aboutDocument) !== document {
            scope = nil
            scopeDocument = nil
        }
        guard request != nil, phase != .idle else { return }
        if aboutDocument !== document { stale = true }
    }
}

/// Ask AI: the PDF's text goes to the person's own Claude Code (the `claude` tool), only when they ask.
extension DocumentWindowController {
    /// An empty folder the tool runs in, the same one every time: no project's files or settings are near it,
    /// and Claude Code keeps no per-folder state for a new folder each run.
    nonisolated static var aiFolder: URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("StitchAI", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Asks Claude Code. The same request about the same pages shows the answer kept from before, unless `fresh`.
    func askAI(_ request: AIAnalysis.Request, fresh: Bool = false) {
        guard !ui.ai.isAsking(request) else { return }
        guard !refusedWhilePagesPending() else { return }
        guard let document = pdfView.document else { return }
        if !fresh, ui.ai.reuse(request, document: document, model: prefs.aiModel, scope: ui.ai.scope) {
            aiTask?.cancel()
            return
        }
        #if DEBUG
        let found = Self.aiCLIOverride ?? AIAnalysis.findCLI()
        #else
        let found = AIAnalysis.findCLI()
        #endif
        guard let cli = found else {
            ui.ai.cliMissing = true
            return
        }
        // The viewer's own file, read again off the main thread; a document with no file is read here.
        let url = aiSourceURL
        let scope = ui.ai.scope
        let only = scope.map(Set.init)
        let total = document.pageCount
        let budget = Self.aiBudget
        // What a white box covers is removed when the PDF is saved; it isn't sent either.
        let covers = AIPages.covers(in: session.overlays)
        let done = request == .toDo ? whatsDone() : AIAnalysis.Done()
        let inMemory = url == nil ? (0..<document.pageCount).filter { only?.contains($0 + 1) ?? true }.map { i in
            AIAnalysis.Page(number: i + 1, text: document.page(at: i).map { AIPages.text(of: $0, without: covers[i] ?? []) } ?? "")
        } : nil
        // The other tab's white boxes already sit on their new pages while its pages are still being put in order:
        // read now, they'd miss what they cover.
        if let tab = comparisonTab(for: request), tab.pagesPending {
            return showToast("“\(tab.session.name)” is still putting its pages in order. Ask again in a moment.")
        }
        ui.ai.cliMissing = false
        aiTask?.cancel()
        let model = prefs.aiModel
        let run = ui.ai.start(request, pageCount: document.pageCount, document: document, model: model)
        let password = session.password
        let title = session.original.deletingPathExtension().lastPathComponent
        let other = comparisonSource(for: request)
        let folder = Self.aiFolder
        let environment = AIRunner.environment(base: ProcessInfo.processInfo.environment, cli: cli,
                                               home: FileManager.default.homeDirectoryForCurrentUser)
        let showScanProgress: @Sendable (Int, Int) -> Void = { [weak self] done, total in
            Task { @MainActor [weak self] in
                guard let self, ui.ai.runID == run, ui.ai.sent == nil else { return }
                ui.ai.scanStatus = total == 1 ? "Reading the scanned page…" : "Reading scanned page \(done + 1) of \(total)…"
            }
        }
        aiTask = Task { [weak self] in
            // The pages as the viewer shows them (rearranged, edited), read off the main thread; scanned pages
            // are read with OCR, in memory. Stop cancels the reading too.
            let reading = Task.detached(priority: .userInitiated) {
                let pages: [AIAnalysis.Page]
                if let inMemory {
                    pages = inMemory
                } else if let url {
                    pages = await AIPages.read(url: url, password: password, only: only, covers: covers,
                                               progress: showScanProgress)
                } else {
                    pages = []
                }
                var otherPages: AIAnalysis.Other?
                if let other {
                    let read = if let inMemory = other.inMemory { inMemory }
                        else if let url = other.url { await AIPages.read(url: url, password: other.password, covers: other.covers) }
                        else { [AIAnalysis.Page]() }
                    otherPages = AIAnalysis.Other(title: other.title, pages: read)
                }
                var prepared = AIAnalysis.prepare(request, title: title, pages: pages, budget: budget,
                                                  scopedFrom: scope == nil ? nil : total,
                                                  other: otherPages, done: done)
                prepared.coveredPages = covers.keys.map { $0 + 1 }.filter(prepared.sentPages.contains).sorted()
                return prepared
            }
            let prepared = await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
            guard let self, !Task.isCancelled, ui.ai.runID == run else { return }
            ui.ai.sent = prepared
            ui.ai.scanStatus = nil
            guard !prepared.sentPages.isEmpty else {
                ui.ai.phase = .failed("Stitch couldn't find any text in this PDF, even reading its pages as scans.")
                return
            }
            let (stream, events) = AsyncStream.makeStream(of: AIAnalysis.Event.self)
            async let outcome = Self.runAI(cli: cli, model: model, prompt: prepared.prompt, folder: folder,
                                           environment: environment, events: events)
            for await event in stream {
                guard !Task.isCancelled, ui.ai.runID == run else { break }
                if case .text(let piece) = event { ui.ai.answer += piece }
            }
            let result = await outcome
            guard ui.ai.runID == run, ui.ai.phase == .running else { return }
            switch result {
            case .success(let whole):
                if !whole.isEmpty { ui.ai.answer = whole }
                ui.ai.phase = .done
                ui.ai.keep(document: document)
            case .failure(let error) where error is CancellationError:
                ui.ai.phase = .stopped
            case .failure(let error):
                ui.ai.phase = .failed(AIAnalysis.plainFailure(error.localizedDescription))
            }
        }
    }

    #if DEBUG
    /// `-StitchDemo ai-flow`'s stand-in for `claude`.
    static var aiCLIOverride: URL?
    /// ai-flow's stand-in for handing a file to Calendar.
    static var aiOpenOverride: ((URL) -> Void)?
    /// ai-flow's small send limit, so its short lease runs over it.
    static var aiBudgetOverride: Int?
    static var aiBudget: Int { aiBudgetOverride ?? AIAnalysis.maxCharacters }
    #else
    static var aiBudget: Int { AIAnalysis.maxCharacters }
    #endif

    /// The file Ask AI reads the viewer's pages from: the latest working copy, in display order. Not the viewer
    /// document's own URL: a text edit replaces pages inside that document, and the edited ones come from a
    /// newer copy.
    var aiSourceURL: URL? { pdfView.document?.documentURL == nil ? nil : session.workingCopy }

    func stopAI() {
        guard ui.ai.isRunning else { return }
        aiTask?.cancel()
        ui.ai.phase = .stopped
    }

    /// Explains the text selected in the PDF.
    func explainSelection() {
        // Text under a white box isn't sent, even when the selection runs across it.
        let selected = pdfView.currentSelection.flatMap { selection in
            pdfView.document.map { AIPages.text(of: selection, in: $0, without: AIPages.covers(in: session.overlays)) }
        }
        let text = (selected ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return showToast("Select some text in the PDF first, then click Explain") }
        askAI(.explain(String(text.prefix(4_000))))
    }

    func askAIQuestion() {
        let question = ui.ai.question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        askAI(ui.ai.request(forQuestion: question))
        // It shows as the answer's title; the field is free for the next question.
        if ui.ai.request?.title == question { ui.ai.question = "" }
    }

    /// A "(p. N)" in the answer: N is a page as the viewer numbers them.
    func goToCitedPage(_ number: Int) {
        guard number >= 1, number <= (pdfView.document?.pageCount ?? 0) else { return }
        goToPage(number - 1)
    }

    /// "(other p. N)" in a comparison: the other PDF's tab, at that page. If it isn't open, it opens (only read,
    /// like any PDF Stitch opens).
    func goToOtherCitedPage(_ number: Int) {
        guard let other = ui.ai.comparedWith, let documents else { return }
        documents.open(other)
        let target = other.standardizedFileURL.resolvingSymlinksInPath()
        documents.windows.first {
            $0 !== self && $0.session.original.standardizedFileURL.resolvingSymlinksInPath() == target
        }?.goToCitedPage(number)
    }

    /// The other PDF a request compares with (nil for one that doesn't).
    private func comparisonURL(for request: AIAnalysis.Request) -> URL? {
        switch request {
        case .compare(let other): other
        case .followUp: ui.ai.comparedWith
        default: nil
        }
    }

    /// The open tab of the other PDF a request compares with, matched however its path is written.
    private func comparisonTab(for request: AIAnalysis.Request) -> DocumentWindowController? {
        guard let url = comparisonURL(for: request) else { return nil }
        return documents?.windows.first { $0 !== self && AIState.sameFile($0.session.original, url) }
    }

    /// The other PDF to send with `request`: the one it compares with, or, for a follow-up on a comparison, the
    /// one that compared with. An open tab is read as its viewer shows it (with its password); a file otherwise.
    private func comparisonSource(for request: AIAnalysis.Request) -> ComparisonSource? {
        guard let url = comparisonURL(for: request) else { return nil }
        let title = url.deletingPathExtension().lastPathComponent
        guard let tab = comparisonTab(for: request)
        else { return ComparisonSource(title: title, url: url, inMemory: nil, password: nil, covers: [:]) }
        let source = tab.aiSourceURL
        let covers = AIPages.covers(in: tab.session.overlays)
        let inMemory = source == nil ? tab.pdfView.document.map { doc in
            (0..<doc.pageCount).map { i in
                AIAnalysis.Page(number: i + 1, text: doc.page(at: i).map { AIPages.text(of: $0, without: covers[i] ?? []) } ?? "")
            }
        } ?? [] : nil
        return ComparisonSource(title: title, url: source, inMemory: inMemory, password: tab.session.password, covers: covers)
    }

    struct ComparisonSource: Sendable {
        let title: String
        let url: URL?
        let inMemory: [AIAnalysis.Page]?
        let password: String?
        /// The other tab's white boxes: what they cover isn't sent.
        let covers: [Int: [CGRect]]
    }

    /// This tab's pages changed: a comparison open in another tab that read them is now out of date.
    func tellComparisonsPagesChanged() {
        let url = session.original
        for tab in documents?.windows ?? [] where tab !== self { tab.ui.ai.otherPDFChanged(url) }
    }

    /// What's done on this copy, for "What to do": the labels of form fields filled in (never their values), and
    /// the pages with a signature or initials placed. Page numbers as the viewer shows them.
    func whatsDone() -> AIAnalysis.Done {
        var done = AIAnalysis.Done()
        if let doc = pdfView.document {
            for i in 0..<doc.pageCount {
                guard let page = doc.page(at: i) else { continue }
                var seen = Set<String>()
                for a in page.annotations where FormBridge.isWidget(a) {
                    let filled = switch a.widgetFieldType {
                    case .text, .choice: !(a.widgetStringValue ?? "").isEmpty
                    case .button: a.buttonWidgetState == .onState
                        && (a.widgetControlType == .checkBoxControl || a.widgetControlType == .radioButtonControl)
                    default: false
                    }
                    let label = Self.fieldLabel(a).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard filled, !label.isEmpty, done.fields.count < 200, seen.insert(label).inserted else { continue }
                    done.fields.append(AIAnalysis.Done.Field(label: String(label.prefix(80)), page: i + 1))
                }
            }
        }
        for overlay in session.overlays {
            switch overlay.kind {
            case .signature: done.signatures.append(overlay.page + 1)
            case .initials: done.initials.append(overlay.page + 1)
            case .text: break
            }
        }
        done.signatures = Array(Set(done.signatures)).sorted()
        done.initials = Array(Set(done.initials)).sorted()
        return done
    }

    /// Earlier answers about this PDF, for the panel's Earlier menu.
    func earlierAIAnswers() -> [AIState.Earlier] {
        pdfView.document.map { ui.ai.earlier(in: $0, model: prefs.aiModel) } ?? []
    }

    /// Shows an earlier answer again, about the pages it was about; nothing is sent.
    func showEarlierAIAnswer(_ earlier: AIState.Earlier) {
        guard !refusedWhilePagesPending(), let document = pdfView.document else { return }
        if ui.ai.showEarlier(earlier, document: document, model: prefs.aiModel, pageCount: document.pageCount) {
            aiTask?.cancel()
        }
    }

    /// The other open PDFs, for "Compare with…".
    func comparisonCandidates() -> [(name: String, url: URL)] {
        (documents?.windows ?? []).filter { $0 !== self }.map { ($0.session.name, $0.session.original) }
    }

    func compareAI(with url: URL) {
        // Its own file: nothing to compare, and "(other p. N)" would have no other tab to go to.
        guard !AIState.sameFile(url, session.original) else {
            return showToast("That's this PDF. Choose another one to compare it with.")
        }
        askAI(.compare(url))
    }

    /// "Compare with…"'s menu: the other open PDFs, then "Choose a PDF…".
    func compareMenu() -> NSMenu {
        let menu = NSMenu()
        for other in comparisonCandidates() {
            menu.addItem(ClosureMenuItem(other.name) { [weak self] in self?.compareAI(with: other.url) })
        }
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }
        menu.addItem(ClosureMenuItem("Choose a PDF…") { [weak self] in self?.chooseComparisonPDF() })
        return menu
    }

    /// Shows "Compare with…"'s menu under the pointer (a full-width button in the panel, as SwiftUI's Menu only
    /// sizes to its title).
    func showCompareMenu() {
        compareMenu().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// "Compare with…" → "Choose a PDF…": any PDF on the Mac; it's only read.
    func chooseComparisonPDF() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.message = "Choose a PDF to compare with “\(session.name)”"
        panel.prompt = "Compare"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.compareAI(with: url)
        }
    }

    /// Key dates → "Add to Calendar…": the answer's dated lines as all-day events, in an .ics file in the work
    /// folder, opened in Calendar, which asks which calendar to add them to (or to cancel).
    func addKeyDatesToCalendar() {
        guard ui.ai.request == .keyDates, ui.ai.phase == .done else { return }
        let events = AICalendar.events(in: ui.ai.answer)
        guard !events.isEmpty else { return }
        let title = session.original.deletingPathExtension().lastPathComponent
        let url: URL
        do {
            url = try Workspace.makeJobDir().appendingPathComponent("Key dates – \(title).ics")
            try AICalendar.ics(events, document: session.name).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            showToast("Couldn't write the dates for Calendar")
            return
        }
        #if DEBUG
        if let open = Self.aiOpenOverride { open(url); return }
        #endif
        let workspace = NSWorkspace.shared
        if let calendar = workspace.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            workspace.open([url], withApplicationAt: calendar, configuration: NSWorkspace.OpenConfiguration())
        } else if !workspace.open(url) {
            showToast("Couldn't open Calendar")
        }
    }

    /// Not signed in → "Sign In in Terminal…": Terminal runs the person's own Claude Code in an empty work folder,
    /// where it walks them through signing in. Only ever on their click.
    func signInToClaude() {
        #if DEBUG
        let found = Self.aiCLIOverride ?? AIAnalysis.findCLI()
        #else
        let found = AIAnalysis.findCLI()
        #endif
        guard let cli = found else { return }
        let script: URL
        do {
            let folder = try Workspace.makeJobDir()
            script = folder.appendingPathComponent("Sign in to Claude Code.command")
            try AIAnalysis.signInScript(cli: cli, folder: folder).write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        } catch {
            showToast("Couldn't open Terminal")
            return
        }
        #if DEBUG
        if let open = Self.aiOpenOverride { open(script); return }
        #endif
        let workspace = NSWorkspace.shared
        if let terminal = workspace.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
            workspace.open([script], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
        } else if !workspace.open(script) {
            showToast("Couldn't open Terminal")
        }
    }

    /// Escape in the question field: stops an answer that's still coming, or clears the question.
    func escapeInAIQuestion() {
        if ui.ai.phase == .running { stopAI() } else { ui.ai.question = "" }
    }

    /// "Ask about the rest": the same request about the pages a long PDF's answer left out.
    func askAIAboutLeftOut() {
        guard let pages = ui.ai.leftOut, let request = ui.ai.request, let document = pdfView.document,
              !refusedWhilePagesPending() else { return }
        ui.ai.choosePages(pages, of: document, pageCount: document.pageCount)
        askAI(request)
    }

    /// Pages panel → Ask AI: ask about only the pages `ids` (the selection), in the Ask AI panel.
    func askAIAbout(pages ids: Set<UUID>) {
        guard !refusedWhilePagesPending(), let document = pdfView.document else { return }
        let numbers = ui.shownPlan.slots.enumerated().filter { ids.contains($0.element.id) }.map { $0.offset + 1 }
        ui.ai.choosePages(numbers, of: document, pageCount: document.pageCount)
        showPanel(.ai)
    }

    /// The panel's "×" on "Only pages 2–3": ask about the whole PDF again.
    func askAIAboutWholePDF() {
        guard let document = pdfView.document else { return }
        ui.ai.choosePages(nil, of: document, pageCount: document.pageCount)
    }

    /// "Rename to …" under a suggested name: the same rename as clicking the title (only the file moves).
    func renameFromSuggestion(_ name: String) {
        if rename(to: name) { showToast("Renamed to “\(session.name)”") }
    }

    func copyAIAnswer() {
        guard !ui.ai.answer.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ui.ai.answer, forType: .string)
        showToast("Copied")
    }

    nonisolated private static func runAI(cli: URL, model: String, prompt: String, folder: URL, environment: [String: String],
                                          events: AsyncStream<AIAnalysis.Event>.Continuation) async -> Result<String, Error> {
        defer { events.finish() }
        do {
            let answer = try await AIRunner.run(cli: cli, arguments: AIAnalysis.arguments(model: model), prompt: prompt, in: folder,
                                                environment: environment) { events.yield($0) }
            return .success(answer)
        } catch {
            return .failure(error)
        }
    }
}

/// A menu item that runs a closure, for menus built in code.
final class ClosureMenuItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(runClosure), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func runClosure() { run() }
}
