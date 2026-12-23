import AppKit
import Observation
import PDFKit

/// One open PDF and everything changed in it: the single source of truth for its document window.
///
/// - `original` is never written. Its name only changes when the person renames it from the
///   title (`moved(to:)`); its contents never do. It's read once, at open, into `snapshot`; rebuilds, saves and
///   text reads use the snapshot, so moving, deleting or overwriting the original while the tab is open changes nothing.
/// - The viewer shows a working copy in the document's temp folder: the original plus `textEdits` and
///   `moves`, then `plan` (pages reordered, turned, deleted, duplicated), applied by MuPDF, so what you see is
///   what gets saved. Overlays are drawn on top of it by the viewer.
/// - Save Copy applies everything to the snapshot afresh and writes a new file (`SaveCopy`).
/// - Pages: callers (the viewer, the panels) speak **display** pages, the working copy's page indexes.
///   `textEdits`, `moves` and the caches are keyed by **source** page, the original's, so a duplicated page
///   shows its edits on every copy; the methods below convert at the boundary and hand back values whose
///   `page` is the display page asked for. `overlays` and History entries hold display pages, moved along by
///   every page action.
@MainActor
@Observable
final class EditSession {
    private(set) var original: URL
    let password: String?
    let workDir: URL
    /// The byte copy of the original taken at open (`working-0.pdf`), kept for the life of the tab: what every
    /// rebuild, save and text read uses. `original` only names saved copies and picks their folder.
    let snapshot: URL
    /// The original's page count.
    let sourcePageCount: Int
    let flags: MuPDFDocument.Flags

    private(set) var workingCopy: URL
    /// Which working copy each page on screen comes from.
    private var shownCopies: ShownCopies
    /// The pages in display order, each showing a page of the original.
    private(set) var plan: PagePlan
    private(set) var textEdits: [TextEdit] = []
    /// Pieces of pages (text, images, drawings) moved somewhere else on their page, or removed.
    private(set) var moves: [PageMove] = []
    private(set) var overlays: [Overlay] = []
    /// Form values that differ from the original (field name → value), harvested from the viewer.
    private(set) var formValues: [String: String] = [:]
    /// The copy this tab saved; later saves update it.
    private(set) var savedCopy: URL?
    /// The file that save wrote, so a later save never replaces something else put at `savedCopy`.
    private var savedCopyID: SaveCopy.FileID?
    private(set) var isRebuilding = false
    /// Every change, for the History panel; its cursor follows undo and redo.
    private(set) var history = HistoryLog() {
        didSet { onHistoryChanged?() }
    }

    @ObservationIgnored let undoManager = UndoManager()
    /// The last History entry the saved copy holds (before any save, the original: nil, no entry). Unsaved means
    /// History's cursor is somewhere else, so undoing back to what was saved isn't "Edited" any more.
    @ObservationIgnored private var savedEntry: Int?
    @ObservationIgnored private var savedFormValues: [String: String] = [:]
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var rebuild: Task<Void, Never>?
    /// Source pages changed since the viewer last got a working copy.
    @ObservationIgnored private var pendingPages = Set<Int>()
    /// The pages were rearranged since the viewer last got a working copy, so it must swap in the whole document.
    @ObservationIgnored private var pendingPlan = false
    @ObservationIgnored private var layoutDoc: MuPDFDocument?
    @ObservationIgnored private var blocksCache: [Int: [TextBlock]] = [:]
    @ObservationIgnored private var readableBlocksCache: [Int: [TextBlock]] = [:]
    @ObservationIgnored private var itemsCache: [Int: [PageItem]] = [:]
    @ObservationIgnored private var pageInfoCache: [Int: MuPDFDocument.PageInfo] = [:]
    /// Reads the pages' text off the main thread when the document opens (`readTextInBackground`).
    @ObservationIgnored private var textRead: Task<Void, Never>?
    /// The background read finished (or failed): pages it didn't cache are read on demand.
    @ObservationIgnored private(set) var textReadDone = false
    @ObservationIgnored private var undoObservers: [NSObjectProtocol] = []
    /// While set, changes are one History entry (`batch`).
    @ObservationIgnored private var batching: (action: String, summary: String, kind: HistoryEntry.Kind, page: Int?)?
    @ObservationIgnored private var batchChanged = false
    /// Counts `UndoManager`'s top-level groups, so History knows which changes undo together.
    @ObservationIgnored private var undoGroup = 0

    /// Called after History changes: a change recorded, or its cursor moved by undo or redo.
    @ObservationIgnored var onHistoryChanged: (() -> Void)?
    /// Called after `overlays` change (the viewer redraws them).
    @ObservationIgnored var onOverlaysChanged: (() -> Void)?
    /// Called with a new working copy and the display pages that changed (every copy of an edited page).
    @ObservationIgnored var onWorkingCopyChanged: ((URL, Set<Int>) -> Void)?
    /// Called instead of `onWorkingCopyChanged` with a new working copy whose pages were rearranged since the
    /// last one: the viewer swaps in the whole document.
    @ObservationIgnored var onPagesChanged: ((URL) -> Void)?
    /// Called when a rebuild fails.
    @ObservationIgnored var onError: ((String) -> Void)?
    /// Called when an edit's new text had to grow past its box (it may overlap other content).
    @ObservationIgnored var onOverflow: (() -> Void)?

    var name: String { original.lastPathComponent }
    /// Pages as shown (and saved).
    var pageCount: Int { plan.slots.count }
    var isSigned: Bool { overlays.contains(where: \.isSigning) }

    /// The original was renamed (by the person, from the title). Later saves are named after it and go beside it.
    func moved(to url: URL) {
        original = url
    }

    /// The original file's identity when it was opened: Save never replaces it, even after Finder moves it and
    /// `original` still names its old place.
    private(set) var originalID: SaveCopy.FileID?

    /// Opens `url` for editing. Throws `MuPDFDocument.Failure.needsPassword` / `.wrongPassword`.
    init(original: URL, password: String?) throws {
        self.original = original
        self.originalID = SaveCopy.FileID.of(original.resolvingSymlinksInPath())
        self.password = password
        let dir = try Workspace.makeJobDir()
        // An APFS clone: instant, and neither the viewer nor MuPDF (which reads lazily) holds the original open,
        // so the layout read for editing is the snapshot's too.
        let copy = dir.appendingPathComponent("working-0.pdf")
        let doc: MuPDFDocument
        do {
            try FileManager.default.copyItem(at: original, to: copy)
            doc = try MuPDFDocument(url: copy, password: password)
            guard doc.pageCount > 0 else { throw MuPDFDocument.Failure.noPages }
        } catch {
            Workspace.remove(dir)
            throw error
        }
        workDir = dir
        sourcePageCount = doc.pageCount
        plan = .identity(pageCount: doc.pageCount)
        flags = doc.flags
        layoutDoc = doc
        snapshot = copy
        workingCopy = copy
        shownCopies = ShownCopies(base: copy)
        // History's cursor follows UndoManager itself, so ⌘Z, the toolbar and the menu all keep it right.
        let center = NotificationCenter.default
        undoObservers = [
            center.addObserver(forName: .NSUndoManagerDidUndoChange, object: undoManager, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.history.undo() }
            },
            center.addObserver(forName: .NSUndoManagerDidRedoChange, object: undoManager, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.history.redo() }
            },
            center.addObserver(forName: .NSUndoManagerDidOpenUndoGroup, object: undoManager, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.undoManager.groupingLevel == 1 else { return }
                    self.undoGroup += 1
                }
            },
        ]
    }

    func close() {
        undoObservers.forEach(NotificationCenter.default.removeObserver)
        undoObservers = []
        rebuild?.cancel()
        textRead?.cancel()
        layoutDoc = nil
        Workspace.remove(workDir)
    }

    // MARK: unsaved changes

    func hasUnsavedChanges(currentForm: [String: String]) -> Bool {
        history.applied.last?.id != savedEntry || currentForm != savedFormValues
    }

    func setFormValues(_ values: [String: String]) {
        formValues = values
    }

    /// Every change goes through here: adds its History entry (not while undoing or redoing, which move History's
    /// cursor instead), which is also what "unsaved" is judged by.
    private func changed(_ action: String, _ summary: @autoclosure () -> String, kind: HistoryEntry.Kind, page: Int?,
                         overlayID: UUID? = nil, textRect: CGRect? = nil) {
        guard !undoManager.isUndoing, !undoManager.isRedoing else { return }
        if batching != nil { batchChanged = true; return }
        history.record(action, summary: summary(), kind: kind, page: page, overlayID: overlayID, textRect: textRect,
                       group: currentGroup)
    }

    /// The undo group the change being made belongs to. Changes are recorded just before their undo is
    /// registered, and registering opens a new group when none is open.
    private var currentGroup: Int {
        undoManager.groupingLevel == 0 ? undoGroup + 1 : undoGroup
    }

    /// Ends the undo step the current event has open (`groupsByEvent`) and opens the next, so what follows undoes
    /// on its own: a page action after the typing it finished. `UndoManager` closes the new one at the end of
    /// this pass of the run loop, as it would have closed the first.
    func beginNewUndoStep() {
        guard undoManager.groupsByEvent, undoManager.groupingLevel == 1 else { return }
        undoManager.endUndoGrouping()
        undoManager.beginUndoGrouping()
    }

    /// Runs `body` as one undo step and one History entry ("Initial all", "Replace All").
    func batch(_ action: String, summary: String, kind: HistoryEntry.Kind, page: Int? = nil, _ body: () -> Void) {
        undoManager.beginUndoGrouping()
        let group = undoGroup
        batching = (action, summary, kind, page)
        batchChanged = false
        body()
        batching = nil
        undoManager.setActionName(action)
        undoManager.endUndoGrouping()
        if batchChanged { history.record(action, summary: summary, kind: kind, page: page, group: group) }
    }

    private static func describe(_ overlay: Overlay) -> String {
        switch overlay.kind {
        case .signature: "signature"
        case .initials: "initials"
        case .text(let box): HistoryLog.quote(box.text)
        }
    }

    private static func kind(of overlay: Overlay) -> HistoryEntry.Kind {
        switch overlay.kind {
        case .signature: .signature
        case .initials: .initials
        case .text: .text
        }
    }

    // MARK: overlays

    func overlay(_ id: UUID) -> Overlay? { overlays.first { $0.id == id } }

    func add(_ overlay: Overlay, actionName: String) {
        overlays.append(overlay)
        let summary: String = switch overlay.kind {
        case .signature: "Signed"
        case .initials: "Initialled"
        case .text(let box): actionName == "Date" ? "Added the date \(HistoryLog.quote(box.text))" : "Added \(HistoryLog.quote(box.text))"
        }
        changed(actionName, summary, kind: Self.kind(of: overlay), page: overlay.page, overlayID: overlay.id)
        undoManager.registerUndo(withTarget: self) { $0.remove(overlay.id, actionName: actionName) }
        undoManager.setActionName(actionName)
        onOverlaysChanged?()
    }

    /// A new, still-empty text box: not undoable until it gets text (`commitNew`), and dropped without a
    /// trace if it never does.
    func addDraft(_ overlay: Overlay) {
        overlays.append(overlay)
        onOverlaysChanged?()
    }

    func discardDraft(_ id: UUID) {
        overlays.removeAll { $0.id == id }
        onOverlaysChanged?()
    }

    /// The draft got its text: one undoable "Text Box" step.
    func commitDraft(_ overlay: Overlay) {
        overlays.removeAll { $0.id == overlay.id }
        add(overlay, actionName: "Text Box")
    }

    func remove(_ id: UUID, actionName: String = "Delete") {
        guard let index = overlays.firstIndex(where: { $0.id == id }) else { return }
        let removed = overlays.remove(at: index)
        changed(actionName, actionName == "Delete" ? "Deleted \(Self.describe(removed))" : "Removed \(Self.describe(removed))",
                kind: .delete, page: removed.page)
        undoManager.registerUndo(withTarget: self) { session in
            session.overlays.insert(removed, at: min(index, session.overlays.count))
            session.changed(actionName, "Restored \(Self.describe(removed))", kind: Self.kind(of: removed), page: removed.page,
                            overlayID: removed.id)
            session.undoManager.registerUndo(withTarget: session) { $0.remove(removed.id, actionName: actionName) }
            session.onOverlaysChanged?()
        }
        undoManager.setActionName(actionName)
        onOverlaysChanged?()
    }

    func update(_ overlay: Overlay, actionName: String) {
        guard let index = overlays.firstIndex(where: { $0.id == overlay.id }), overlays[index] != overlay else { return }
        let before = overlays[index]
        overlays[index] = overlay
        let what = Self.describe(overlay)
        let summary: String = switch actionName {
        case "Move": "Moved \(what)"
        case "Resize": "Resized \(what)"
        case "Format Text": "Formatted \(what)"
        case "Typing": HistoryLog.changeSummary(from: before.textBox?.text ?? "", to: overlay.textBox?.text ?? "")
        default: "\(actionName): \(what)"
        }
        let kind: HistoryEntry.Kind = switch actionName {
        case "Move", "Resize": .move
        case "Format Text": .format
        default: Self.kind(of: overlay)
        }
        changed(actionName, summary, kind: kind, page: overlay.page, overlayID: overlay.id)
        undoManager.registerUndo(withTarget: self) { $0.update(before, actionName: actionName) }
        undoManager.setActionName(actionName)
        onOverlaysChanged?()
    }

    // MARK: text already in the PDF

    /// The original's page shown at a display page.
    private func source(_ page: Int) -> Int? { plan.slot(at: page)?.source }

    /// The original page's geometry, for a display page. Its user space is the shown page's too (/Rotate
    /// doesn't change user space), so convert through user space on turned pages.
    func pageInfo(_ page: Int) -> MuPDFDocument.PageInfo? {
        source(page).flatMap(sourceInfo)
    }

    private func sourceInfo(_ page: Int) -> MuPDFDocument.PageInfo? {
        if let hit = pageInfoCache[page] { return hit }
        let info = try? layoutDoc?.pageInfo(page)
        pageInfoCache[page] = info
        return info
    }

    /// The original's text blocks on a display page (cached). Empty for scans.
    func blocks(onPage page: Int) -> [TextBlock] {
        guard let source = source(page) else { return [] }
        return sourceBlocks(source).map { shown($0, \.page, on: page) }
    }

    private func sourceBlocks(_ page: Int) -> [TextBlock] {
        if let hit = blocksCache[page] { return hit }
        let chars = (try? layoutDoc?.chars(onPage: page)) ?? []
        let blocks = TextLayout.blocks(from: chars, page: page)
        blocksCache[page] = blocks
        return blocks
    }

    /// All the text on a display page, a searchable scan's invisible OCR layer included (cached). For
    /// reading it (To-Do), never for editing: that's `blocks(onPage:)`.
    func readableBlocks(onPage page: Int) -> [TextBlock] {
        guard let source = source(page) else { return [] }
        let blocks: [TextBlock]
        if let hit = readableBlocksCache[source] {
            blocks = hit
        } else {
            let chars = (try? layoutDoc?.chars(onPage: source)) ?? []
            blocks = TextLayout.blocks(from: chars, page: source, includeInvisible: true)
            readableBlocksCache[source] = blocks
        }
        return blocks.map { shown($0, \.page, on: page) }
    }

    /// The readable blocks on a display page if its text was already read, without reading it. Before the
    /// background read finishes, a page it hasn't reached gives nil.
    func readableBlocksIfRead(onPage page: Int) -> [TextBlock]? {
        guard let source = source(page) else { return [] }
        guard textReadDone || readableBlocksCache[source] != nil else { return nil }
        return readableBlocks(onPage: page)
    }

    /// Reads the original's text from the snapshot (up to `maxPages` source pages) in the background with its own MuPDF document
    /// (contexts are per thread), fills the text caches on the main actor, then calls `done`. Opening a long PDF
    /// no longer reads every page on the main thread.
    func readTextInBackground(maxPages: Int, done: @escaping @MainActor () -> Void) {
        textRead?.cancel()
        let url = snapshot, password = password
        let count = sourcePageCount <= maxPages ? sourcePageCount : 0
        textRead = Task { [weak self] in
            let reader = Task.detached(priority: .userInitiated) { () -> [Int: (editable: [TextBlock], readable: [TextBlock])] in
                guard count > 0, let doc = try? MuPDFDocument(url: url, password: password) else { return [:] }
                var read: [Int: (editable: [TextBlock], readable: [TextBlock])] = [:]
                for page in 0..<count {
                    if Task.isCancelled { return [:] }
                    guard let chars = try? doc.chars(onPage: page) else { continue }
                    read[page] = (TextLayout.blocks(from: chars, page: page),
                                  TextLayout.blocks(from: chars, page: page, includeInvisible: true))
                }
                return read
            }
            let read = await withTaskCancellationHandler { await reader.value } onCancel: { reader.cancel() }
            guard let self, !Task.isCancelled else { return }
            for (page, blocks) in read {
                if blocksCache[page] == nil { blocksCache[page] = blocks.editable }
                if readableBlocksCache[page] == nil { readableBlocksCache[page] = blocks.readable }
            }
            // Only when every page was read: a document too long to read skips it, and treating its text as read
            // would have To-Do read every page on the main thread once enough pages are deleted.
            textReadDone = count == sourcePageCount
            done()
        }
    }

    /// A value keyed by source page, as handed out for a display page.
    private func shown<T>(_ value: T, _ page: WritableKeyPath<T, Int>, on display: Int) -> T {
        var value = value
        value[keyPath: page] = display
        return value
    }

    func edit(_ id: UUID) -> TextEdit? { textEdits.first { $0.id == id } }

    /// The edit, or else the original block, under a display-space point. Text that was moved is found
    /// where it is now; `offset` says how far it went from its block.
    func editTarget(at point: CGPoint, page: Int) -> (edit: TextEdit?, block: TextBlock, offset: CGSize)? {
        guard let source = source(page) else { return nil }
        var point = point
        var offset = CGSize.zero
        let pageMoves = moves.filter { $0.page == source }
        if let move = pageMoves.last(where: { !$0.deleted && $0.destination.insetBy(dx: -2, dy: -2).contains(point) }) {
            offset = move.offset
            point = CGPoint(x: point.x - offset.width, y: point.y - offset.height)
        } else if pageMoves.contains(where: { $0.source.contains(point) }) {
            return nil   // it was here, but it's gone
        }
        for edit in textEdits.reversed() where edit.page == source {
            if TextLayout.layout(edit).rect.insetBy(dx: -2, dy: -2).contains(point) {
                let edit = shown(edit, \.block.page, on: page)
                return (edit, edit.block, offset)
            }
        }
        let covered = textEdits.filter { $0.page == source }.map(\.block.rect)
        guard let block = sourceBlocks(source).first(where: { $0.rect.insetBy(dx: -2, dy: -2).contains(point) }),
              !covered.contains(block.rect) else { return nil }
        return (nil, shown(block, \.page, on: page), offset)
    }

    // MARK: moving what's on the page

    /// The original's pieces on a display page (cached): runs of text, images and drawings.
    func items(onPage page: Int) -> [PageItem] {
        guard let source = source(page) else { return [] }
        return sourceItems(source).map { shown($0, \.page, on: page) }
    }

    private func sourceItems(_ page: Int) -> [PageItem] {
        if let hit = itemsCache[page] { return hit }
        guard let doc = layoutDoc, let info = sourceInfo(page) else { return [] }
        let chars = (try? doc.chars(onPage: page)) ?? []
        let objects = (try? doc.objects(onPage: page)) ?? []
        let items = PageItems.items(chars: chars, objects: objects, page: page, pageSize: info.displaySize)
        itemsCache[page] = items
        return items
    }

    /// Where a piece is shown now (display space): moved, and grown by text edited inside it.
    func currentRect(of item: PageItem) -> CGRect? {
        guard let source = source(item.page) else { return nil }
        let move = moves.first { $0.page == source && $0.source == item.rect }
        if move?.deleted == true { return nil }
        var rect = item.rect
        for edit in textEdits where edit.page == source && edit.block.rect.intersects(item.rect) {
            rect = rect.union(TextLayout.layout(edit).rect)
        }
        return rect.offsetBy(dx: move?.offset.width ?? 0, dy: move?.offset.height ?? 0)
    }

    /// The piece under a display-space point, with where it is shown now. Moved pieces lie on top.
    func item(at point: CGPoint, page: Int) -> (item: PageItem, rect: CGRect)? {
        guard let source = source(page) else { return nil }
        let moved = moves.filter { $0.page == source && $0.offset != .zero }.map(\.source)
        let hits = items(onPage: page).compactMap { item -> (item: PageItem, rect: CGRect, moved: Bool)? in
            guard let rect = currentRect(of: item), rect.insetBy(dx: -2, dy: -2).contains(point) else { return nil }
            return (item, rect, moved.contains(item.rect))
        }
        let best = hits.min { a, b in
            if a.moved != b.moved { return a.moved }
            return a.rect.width * a.rect.height < b.rect.width * b.rect.height
        }
        return best.map { ($0.item, $0.rect) }
    }

    /// Moves a piece by a display-space distance. Moving it back where it was forgets the move.
    func move(_ item: PageItem, by delta: CGSize) {
        guard delta != .zero, let source = source(item.page) else { return }
        var list = moves
        if let i = list.firstIndex(where: { $0.page == source && $0.source == item.rect }) {
            list[i].offset = CGSize(width: list[i].offset.width + delta.width, height: list[i].offset.height + delta.height)
            if abs(list[i].offset.width) < 0.01, abs(list[i].offset.height) < 0.01, !list[i].deleted { list.remove(at: i) }
        } else {
            list.append(PageMove(page: source, source: item.rect, offset: delta))
        }
        let rect = (currentRect(of: item) ?? item.rect).offsetBy(dx: delta.width, dy: delta.height)
        setMoves(list, source: source, page: item.page, actionName: "Move", summary: "Moved \(item.label)", kind: .move,
                 rect: rect)
    }

    /// Removes a piece from the page.
    func delete(_ item: PageItem) {
        guard let source = source(item.page) else { return }
        var list = moves
        if let i = list.firstIndex(where: { $0.page == source && $0.source == item.rect }) {
            guard !list[i].deleted else { return }
            list[i].deleted = true
        } else {
            list.append(PageMove(page: source, source: item.rect, offset: .zero, deleted: true))
        }
        setMoves(list, source: source, page: item.page, actionName: "Delete", summary: "Deleted \(item.label)", kind: .delete,
                 rect: nil)
    }

    /// `source` is the original's page that changed; `page` the display page History shows.
    private func setMoves(_ list: [PageMove], source: Int, page: Int, actionName: String, summary: String,
                          kind: HistoryEntry.Kind, rect: CGRect?) {
        let before = moves
        moves = list
        changed(actionName, summary, kind: kind, page: page, textRect: rect)
        undoManager.registerUndo(withTarget: self) {
            $0.setMoves(before, source: source, page: page, actionName: actionName, summary: summary, kind: kind, rect: rect)
        }
        undoManager.setActionName(actionName)
        rebuildWorkingCopy(pages: [source])
    }

    /// Adds or changes an edit. Changing it back to the original text removes it.
    func commitText(_ text: String, for block: TextBlock, editing existing: TextEdit?) {
        guard let source = source(block.page) else { return }
        let trimmed = text.replacingOccurrences(of: "\r", with: "")
        var edits = textEdits
        guard let was = change(&edits, to: trimmed, block: block, source: source, editing: existing) else { return }
        setTextEdits(edits, pages: [source], page: block.page, actionName: "Edit Text",
                     summary: HistoryLog.changeSummary(from: was, to: trimmed), rect: block.rect)
    }

    /// Several edits at once (Replace All): one undo step and one rebuild.
    func commitTexts(_ changes: [(text: String, block: TextBlock, existing: TextEdit?)], actionName: String, summary: String) {
        var edits = textEdits
        var pages = Set<Int>(), shownPages = Set<Int>()
        for change in changes {
            guard let source = source(change.block.page) else { continue }
            let trimmed = change.text.replacingOccurrences(of: "\r", with: "")
            guard self.change(&edits, to: trimmed, block: change.block, source: source, editing: change.existing) != nil
            else { continue }
            pages.insert(source)
            shownPages.insert(change.block.page)
        }
        guard !pages.isEmpty else { return }
        setTextEdits(edits, pages: pages, page: shownPages.count == 1 ? shownPages.first : nil, actionName: actionName,
                     summary: summary, rect: nil)
    }

    /// Sets a block's new text in `edits`: adds an edit, changes it, or removes it when the text is the original's
    /// again. A block of the original has at most one edit, so one already on it (made through another copy of a
    /// duplicated page) is changed rather than a second added. Returns the text it had, or nil when nothing changed.
    private func change(_ edits: inout [TextEdit], to text: String, block: TextBlock, source: Int,
                        editing existing: TextEdit?) -> String? {
        let i = existing.flatMap { e in edits.firstIndex { $0.id == e.id } }
            ?? edits.firstIndex { $0.page == source && $0.block.rect == block.rect }
        guard let i else {
            if text == block.text { return nil }
            edits.append(TextEdit(block: shown(block, \.page, on: source), text: text))
            return block.text
        }
        let was = edits[i].text
        if text == was { return nil }
        if text == block.text { edits.remove(at: i) } else { edits[i].text = text }
        return was
    }

    /// `pages` are the original's pages that changed; `page` the display page History shows.
    private func setTextEdits(_ edits: [TextEdit], pages: Set<Int>, page: Int?, actionName: String, summary: String,
                              rect: CGRect?) {
        let before = textEdits
        textEdits = edits
        changed(actionName, summary, kind: .textEdit, page: page, textRect: rect)
        undoManager.registerUndo(withTarget: self) {
            $0.setTextEdits(before, pages: pages, page: page, actionName: actionName, summary: summary, rect: rect)
        }
        undoManager.setActionName(actionName)
        rebuildWorkingCopy(pages: pages)
        // The edits this change made or changed (not just the newest: changing an earlier one keeps its place).
        let touched = edits.filter { edit in pages.contains(edit.page) && !before.contains(edit) }
        if touched.contains(where: { TextLayout.layout($0).grew && overlapsOtherText($0) }) { onOverflow?() }
    }

    /// Checked where things are now: the edit and the other text each go with any piece they were moved in.
    private func overlapsOtherText(_ edit: TextEdit) -> Bool {
        guard let shift = PageMove.offset(of: edit.block.rect, page: edit.page, in: moves) else { return false }
        let laid = TextLayout.layout(edit).rect.offsetBy(dx: shift.width, dy: shift.height)
        return sourceBlocks(edit.page).contains { block in
            guard block.rect != edit.block.rect,
                  let other = PageMove.offset(of: block.rect, page: edit.page, in: moves) else { return false }
            return block.rect.offsetBy(dx: other.width, dy: other.height).intersects(laid)
        }
    }

    /// Re-applies every text edit, move and the plan to the snapshot in the background and hands the viewer the
    /// result. `pages` are the original's pages that changed; `planChanged` says the pages were rearranged.
    /// Only the latest rebuild reaches the viewer, so what earlier ones changed is kept until one does: a
    /// rebuild after any page action since the last working copy swaps the whole document (`onPagesChanged`);
    /// otherwise the viewer replaces every display page showing a changed page (`onWorkingCopyChanged`).
    private func rebuildWorkingCopy(pages: Set<Int> = [], planChanged: Bool = false) {
        pendingPages.formUnion(pages)
        if planChanged { pendingPlan = true }
        rebuild?.cancel()
        generation += 1
        let gen = generation, edits = textEdits, moves = moves, plan = plan, input = snapshot, password = password
        let dir = workDir
        isRebuilding = true
        rebuild = Task { [weak self] in
            let work = Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                Result {
                    let out = dir.appendingPathComponent("working-\(gen).pdf")
                    let doc = try MuPDFDocument(url: input, password: password)
                    try StampRenderer.apply(edits, moves: moves, to: doc, workDir: dir)
                    try doc.apply(plan)
                    try Task.checkCancellation()
                    try doc.save(to: out)
                    return out
                }
            }
            // A detached task doesn't inherit cancellation: pass it on, so a superseded rebuild really stops.
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard let self, !Task.isCancelled, gen == generation else {
                // Superseded: its working copy (if it got that far) will never be shown.
                if case .success(let url) = result { try? FileManager.default.removeItem(at: url) }
                return
            }
            isRebuilding = false
            switch result {
            case .success(let url):
                let whole = pendingPlan
                let shown = Set(pendingPages.flatMap(plan.displayIndexes(ofSource:)))
                pendingPlan = false
                pendingPages = []
                if whole { onPagesChanged?(url) } else { onWorkingCopyChanged?(url, shown) }
                // A partial swap replaces only the changed pages: the others still come from earlier copies, which
                // stay until no page on screen comes from them.
                let gone = whole ? shownCopies.showWhole(url) : shownCopies.show(url, pages: shown)
                // A copy no page comes from is removed at once, and then isn't the working copy.
                if !gone.contains(url) { workingCopy = url }
                for copy in gone where copy != snapshot { try? FileManager.default.removeItem(at: copy) }
            case .failure(let error):
                onError?(error.localizedDescription)
            }
        }
    }

    // MARK: saving

    func saveRequest(fallbackFolder: URL, exactDestination: URL? = nil, flatten: Bool = false,
                     protected: [URL] = [], protectedIDs: [SaveCopy.FileID] = []) -> SaveCopy.Request {
        SaveCopy.Request(original: original, source: snapshot, password: password, textEdits: textEdits, moves: moves, plan: plan,
                         formValues: formValues,
                         overlays: overlays, flatten: flatten, previousCopy: exactDestination == nil ? savedCopy : nil,
                         previousCopyID: exactDestination == nil ? savedCopyID : nil,
                         exactDestination: exactDestination, protected: protected,
                         protectedIDs: [originalID].compactMap { $0 } + protectedIDs, fallbackFolder: fallbackFolder,
                         workDir: workDir)
    }

    /// A request that writes only these pages (slot ids, in display order) to `destination`: the text edits, moves,
    /// form values and password carry over, and so do the overlays on those pages, remapped to the new page numbers.
    func extractRequest(_ ids: Set<UUID>, formValues values: [String: String], to destination: URL,
                        protected: [URL] = [], protectedIDs: [SaveCopy.FileID] = []) -> SaveCopy.Request {
        let subset = plan.subset(ids)
        var request = saveRequest(fallbackFolder: destination.deletingLastPathComponent(), exactDestination: destination,
                                  protected: protected, protectedIDs: protectedIDs)
        request.plan = subset
        request.neverReplace = true
        request.formValues = values
        request.overlays = overlays.compactMap { overlay in
            guard let slot = plan.slot(at: overlay.page), let index = subset.index(of: slot.id) else { return nil }
            var moved = overlay
            moved.page = index
            return moved
        }
        return request
    }

    /// What a save request is built from. Saving runs in the background and the person can keep editing, so
    /// take this with the request and hand it to `didSave`: only what the copy holds counts as saved.
    struct SavePoint {
        fileprivate let formValues: [String: String]
        /// The last applied History entry (nil: none), where History's "Saved" marker goes.
        fileprivate let historyEntry: Int?
    }

    var savePoint: SavePoint {
        SavePoint(formValues: formValues, historyEntry: history.applied.last?.id)
    }

    /// `point` is the `savePoint` taken with the request; nil means the copy holds everything as it is now.
    func didSave(to url: URL, fileID: SaveCopy.FileID? = nil, at point: SavePoint? = nil) {
        let point = point ?? savePoint
        savedCopy = url
        savedCopyID = fileID
        savedEntry = point.historyEntry
        savedFormValues = point.formValues
        history.saved(url.lastPathComponent, afterEntry: point.historyEntry)
    }

    // MARK: changes the viewer makes (form fields)

    /// Records a change the viewer applied itself (Fill My Info, a detail dropped on a field) as one
    /// undoable step: `apply(before)` undoes it, `apply(after)` redoes it.
    func recordFormChange(_ actionName: String, summary: String, page: Int?, before: [String: String],
                          after: [String: String], apply: @escaping @MainActor ([String: String]) -> Void) {
        changed(actionName, summary, kind: .fill, page: page)
        undoManager.registerUndo(withTarget: self) { session in
            apply(before)
            session.recordFormChange(actionName, summary: summary, page: page, before: after, after: before, apply: apply)
        }
        undoManager.setActionName(actionName)
    }
}

// MARK: pages

extension EditSession {
    /// Moves the pages to `index`, counted in display order before the move (`PagePlan.move`).
    func movePages(_ ids: Set<UUID>, to index: Int) {
        let from = displayPages(ids)
        var next = plan
        next.move(ids, to: index)
        let to = next.slots.indices.filter { ids.contains(next.slots[$0].id) }
        let summary = from.count == 1 ? "Moved page \(from[0] + 1) to \(to[0] + 1)" : "Moved \(from.count) pages"
        changePages(next, "Move Pages", summary: summary, page: to.first)
    }

    /// Turns the pages by a quarter turn (positive is clockwise).
    func rotatePages(_ ids: Set<UUID>, by degrees: Int) {
        let pages = displayPages(ids)
        var next = plan
        next.rotate(ids, by: degrees)
        let way = switch (degrees % 360 + 360) % 360 {
        case 90: "right"
        case 270: "left"
        default: "180°"
        }
        let summary = pages.count == 1 ? "Rotated page \(pages[0] + 1) \(way)" : "Rotated \(pages.count) pages \(way)"
        changePages(next, "Rotate", summary: summary, page: pages.first)
    }

    /// Deletes the pages, and the overlays on them, which it returns. Refuses to delete every page.
    @discardableResult
    func deletePages(_ ids: Set<UUID>) -> [Overlay] {
        let pages = displayPages(ids)
        var next = plan
        guard next.delete(ids) else { return [] }
        let summary = pages.count == 1 ? "Deleted page \(pages[0] + 1)" : "Deleted \(pages.count) pages"
        return changePages(next, "Delete Pages", summary: summary, page: min(pages[0], next.slots.count - 1))
    }

    /// Puts a copy of each page right after it (without its overlays). Returns the copies' slot ids.
    @discardableResult
    func duplicatePages(_ ids: Set<UUID>) -> [UUID] {
        let pages = displayPages(ids)
        var next = plan
        let copies = next.duplicate(ids)
        let summary = pages.count == 1 ? "Duplicated page \(pages[0] + 1)" : "Duplicated \(pages.count) pages"
        changePages(next, "Duplicate Pages", summary: summary, page: copies.first.flatMap(next.index(of:)))
        return copies
    }

    /// How many changes show on display page `page`: text edits and moved pieces of the original page it shows
    /// (so every copy of a duplicate counts them), plus what's placed on that page itself.
    func changeCount(onDisplayPage page: Int) -> Int {
        guard let source = plan.slot(at: page)?.source else { return 0 }
        return overlays.filter { $0.page == page }.count + textEdits.filter { $0.page == source }.count
            + moves.filter { $0.page == source }.count
    }

    /// Display pages of these slots, in order.
    private func displayPages(_ ids: Set<UUID>) -> [Int] {
        plan.slots.indices.filter { ids.contains(plan.slots[$0].id) }
    }

    /// Switches to `next`: overlays follow their slots, and those on deleted pages go (returned). One undo step
    /// and one History entry; nothing when the plan didn't change.
    @discardableResult
    private func changePages(_ next: PagePlan, _ actionName: String, summary: String, page: Int?) -> [Overlay] {
        guard next != plan else { return [] }
        var kept: [Overlay] = [], removed: [Overlay] = []
        for var overlay in overlays {
            if let slot = plan.slot(at: overlay.page) {
                guard let index = next.index(of: slot.id) else { removed.append(overlay); continue }
                overlay.page = index
            }
            kept.append(overlay)
        }
        setPlan(next, overlays: kept, restoring: [:], actionName: actionName, summary: summary, page: page)
        return removed
    }

    /// Puts a plan and its overlays in place. History's pages follow their slots (those on pages that are gone
    /// are cleared) and `pages` (entry id → page) are given back. Registers the reverse as the undo.
    private func setPlan(_ next: PagePlan, overlays nextOverlays: [Overlay], restoring pages: [Int: Int],
                         actionName: String, summary: String, page: Int?) {
        let before = plan, beforeOverlays = overlays
        let cleared = history.remapPages { before.slot(at: $0).flatMap { next.index(of: $0.id) } }
        history.restorePages(pages)
        plan = next
        overlays = nextOverlays
        changed(actionName, summary, kind: .pages, page: page)
        undoManager.registerUndo(withTarget: self) {
            $0.setPlan(before, overlays: beforeOverlays, restoring: cleared, actionName: actionName, summary: summary,
                       page: page)
        }
        undoManager.setActionName(actionName)
        rebuildWorkingCopy(planChanged: true)
        onOverlaysChanged?()
    }
}

/// The working copies the viewer's pages come from. The viewer swaps in a rebuilt copy whole (the page plan
/// changed) or page by page (only some pages changed), and a copy may be deleted only once no shown page comes
/// from it any more.
struct ShownCopies: Equatable, Sendable {
    /// What every page not swapped in since the last whole swap comes from.
    private(set) var base: URL
    /// Display page → the copy it was last swapped in from.
    private var pages: [Int: URL] = [:]

    init(base: URL) { self.base = base }

    var inUse: Set<URL> { Set(pages.values).union([base]) }

    /// The whole document now comes from `url`: returns every earlier copy.
    mutating func showWhole(_ url: URL) -> [URL] {
        let gone = inUse.subtracting([url])
        base = url
        pages = [:]
        return Array(gone)
    }

    /// `shown` pages now come from `url`; the rest are unchanged. Returns the copies no page comes from any more,
    /// `url` itself included when no page comes from it (its changed pages were all deleted from the plan).
    mutating func show(_ url: URL, pages shown: Set<Int>) -> [URL] {
        let before = inUse.union([url])
        for page in shown { pages[page] = url }
        return Array(before.subtracting(inUse))
    }
}
