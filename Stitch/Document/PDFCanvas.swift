import AppKit
import PDFKit
import SwiftUI

/// SwiftUI wrapper for the document window's PDF view (owned by `DocumentWindowController`).
struct PDFCanvas: NSViewRepresentable {
    let view: StitchPDFView
    func makeNSView(context: Context) -> StitchPDFView { view }
    func updateNSView(_ nsView: StitchPDFView, context: Context) {}
}

/// PDFKit's view plus Stitch's tools: overlays you can select, drag, resize and delete; text boxes;
/// and, while editing, click-to-edit for text already in the PDF and drag-to-move for anything on a page
/// (text, images, drawings). PDFKit still does scrolling, zooming, text selection
/// and form fields.
final class StitchPDFView: PDFView {
    enum Tool: Equatable {
        case select, editText, textBox
        /// Armed from the Sign or My Info panel: the next click on a page places it.
        case place(PlaceItem)
    }

    private enum Drag {
        case move(Overlay, start: NSPoint)
        case resize(Overlay, anchor: NSPoint, viewSize: NSSize)
        /// A piece of the page (`shown`: where it is now, display space), picked up while editing.
        case item(PageItem, shown: CGRect, start: NSPoint, lifted: Bool)
    }

    weak var session: EditSession?
    var tool: Tool = .select {
        didSet {
            if tool != .editText {
                hoverChrome.isHidden = true
                selectedItem = nil
            }
            onToolChanged?(tool)
            window?.invalidateCursorRects(for: self)
        }
    }

    private(set) var selectedID: UUID? {
        didSet { if oldValue != selectedID { onSelectionChanged?(selectedID); layoutChrome() } }
    }

    /// A piece of the page selected while editing (click an image or drawing): arrows nudge it, Delete
    /// removes it.
    private(set) var selectedItem: PageItem? {
        didSet { if oldValue != selectedItem { layoutChrome() } }
    }

    var onSelectionChanged: ((UUID?) -> Void)?
    var onToolChanged: ((Tool) -> Void)?
    var onMessage: ((String) -> Void)?
    /// Asks the window to place a new text box at a page point.
    var onPlaceTextBox: ((Int, CGPoint) -> Void)?
    /// Asks the window to place an item (dropped, or the armed `place` tool clicked) at a page point.
    var onPlaceItem: ((PlaceItem, Int, CGPoint) -> Void)?
    /// For the drop preview: the upright size an item would get, and the spot it would fit into there.
    var placeSize: ((PlaceItem) -> CGSize?)?
    var placeTarget: ((PlaceItem, Int, CGPoint) -> CGRect?)?
    /// True while the session's pages are rearranged but this view still shows the old ones: its page numbers
    /// aren't the session's, so nothing is placed, moved or edited on a page until the new ones arrive.
    var editsHeld: () -> Bool = { false }
    /// Something was refused because of `editsHeld`.
    var onHeld: (() -> Void)?
    /// "Explain with Ask AI" in the right-click menu on selected text.
    var onExplainSelection: (() -> Void)?

    /// Where the person last clicked on a page, for placing signatures "where you last clicked".
    private(set) var lastClick: (page: Int, point: CGPoint, time: Date)?

    private var annotationsByID: [UUID: OverlayAnnotation] = [:]
    private var drag: Drag?
    /// Held strongly here: `PDFView.delegate` is weak.
    private let linkGuard = LinkGuard()
    private let selectionChrome = SelectionChrome()
    private let hoverChrome = SelectionChrome()
    private weak var editor: InlineTextEditor?
    private var editingOverlay: UUID?
    private let dropChrome = SelectionChrome()
    private let outlineChrome = SelectionChrome()
    private var outlined: (rect: CGRect, page: Int)?
    private let itemChrome = SelectionChrome()
    /// While a piece is dragged: a picture of it following the pointer, and paper over where it was.
    /// They stay until the rebuilt page arrives, so the piece never jumps back.
    private var lift: (image: NSImageView, cover: NSView, token: UUID)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoScales = true
        displayMode = .singlePageContinuous
        displaysPageBreaks = true
        pageShadowsEnabled = true
        backgroundColor = .underPageBackgroundColor
        displayBox = .cropBox
        hoverChrome.style = .hover
        hoverChrome.isHidden = true
        dropChrome.style = .hover
        dropChrome.isHidden = true
        outlineChrome.style = .hover
        outlineChrome.isHidden = true
        itemChrome.style = .editing
        itemChrome.isHidden = true
        registerForDraggedTypes([PlaceItem.pasteboardType])
        // Links in the PDF go through `LinkGuard`. Never make the view its own delegate: PDFView forwards
        // some of its own delegate calls (e.g. scale changes) to its delegate, so that recurses forever.
        delegate = linkGuard
        selectionChrome.isHidden = true
        NotificationCenter.default.addObserver(self, selector: #selector(geometryChanged), name: .PDFViewScaleChanged, object: self)
        NotificationCenter.default.addObserver(self, selector: #selector(geometryChanged), name: .PDFViewDisplayModeChanged, object: self)
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }

    // MARK: document

    /// Shows a document, keeping the place you were looking at when it's a newer working copy: the same spot
    /// on the same page, or on page `onPage` when its pages were rearranged.
    func show(_ doc: PDFDocument, keepPosition: Bool, onPage: Int? = nil) {
        cancelDrag()
        endLift()
        let destination = keepPosition ? currentDestination : nil
        let index = onPage ?? destination?.page.flatMap { page in document?.index(for: page) }
        let scale = scaleFactor
        let auto = autoScales
        annotationsByID = [:]
        selectedItem = nil
        document = doc
        if keepPosition {
            if !auto { scaleFactor = scale }
            if let destination, let index, let same = doc.page(at: index) {
                go(to: PDFDestination(page: same, at: destination.point))
            }
        }
        syncOverlays()
    }

    /// Swaps in rebuilt pages from a new working copy, so the rest of the document doesn't move.
    func replacePages(_ indexes: Set<Int>, from newDoc: PDFDocument, form: [String: String]) {
        guard let doc = document, doc.pageCount == newDoc.pageCount else { return show(newDoc, keepPosition: true) }
        endLift()
        let destination = currentDestination
        let destIndex = destination?.page.map { doc.index(for: $0) }
        let sorted = indexes.sorted().filter { $0 < newDoc.pageCount }
        let fresh = sorted.compactMap { newDoc.page(at: $0) }
        for index in sorted.reversed() { newDoc.removePage(at: index) }
        for (index, page) in zip(sorted, fresh) {
            for (id, a) in annotationsByID where a.page == doc.page(at: index) { annotationsByID[id] = nil }
            doc.removePage(at: index)
            doc.insert(page, at: index)
            FormBridge.apply(form, to: page)
        }
        layoutDocumentView()
        if let destination, let destIndex, let page = doc.page(at: destIndex) {
            go(to: PDFDestination(page: page, at: destination.point))
        }
        syncOverlays()
    }

    /// The pages were rearranged: "where you last clicked" follows its page (or is forgotten with it).
    func remapLastClick(_ page: (Int) -> Int?) {
        guard let last = lastClick else { return }
        lastClick = page(last.page).map { (page: $0, point: last.point, time: last.time) }
    }

    // MARK: overlays

    func syncOverlays() {
        guard let doc = document, let session else { return }
        var live = Set<UUID>()
        var touched = Set<PDFPage>()
        for overlay in session.overlays {
            live.insert(overlay.id)
            guard let page = doc.page(at: overlay.page) else { continue }
            if let a = annotationsByID[overlay.id] {
                if a.page !== page {
                    if let old = a.page { old.removeAnnotation(a); touched.insert(old) }
                    page.addAnnotation(a)
                }
                if a.overlay != overlay { a.update(overlay) }
            } else {
                let a = OverlayAnnotation(overlay)
                page.addAnnotation(a)
                annotationsByID[overlay.id] = a
            }
            touched.insert(page)
        }
        for (id, a) in annotationsByID where !live.contains(id) {
            if let page = a.page { page.removeAnnotation(a); touched.insert(page) }
            annotationsByID[id] = nil
        }
        touched.forEach { annotationsChanged(on: $0) }
        if let selectedID, !live.contains(selectedID) { self.selectedID = nil }
        layoutChrome()
    }

    func select(_ id: UUID?) {
        selectedID = id
        if id != nil { window?.makeFirstResponder(self) }
    }

    private func overlay(at point: CGPoint, page: Int) -> Overlay? {
        session?.overlays.last { $0.page == page && $0.rect.insetBy(dx: -2, dy: -2).contains(point) }
    }

    // MARK: geometry

    func viewRect(_ rect: CGRect, page: Int) -> NSRect? {
        guard let p = document?.page(at: page) else { return nil }
        return convert(rect, from: p)
    }

    /// A display-space rect (MuPDF's: as the page is shown, y down) in view coordinates.
    private func displayViewRect(_ rect: CGRect, page: Int) -> NSRect? {
        guard let info = session?.pageInfo(page) else { return nil }
        return viewRect(rect.applying(info.toUserSpace), page: page)
    }

    private func docViewRect(_ viewRect: NSRect) -> NSRect? {
        guard let dv = documentView else { return nil }
        return dv.convert(viewRect, from: self)
    }

    /// A user-space rect on `page` for something `upright` big whose top-left (as shown) is at `topLeft`
    /// (view coordinates).
    private func pageRect(topLeft: NSPoint, upright: CGSize, page: Int) -> CGRect? {
        guard let p = document?.page(at: page) else { return nil }
        let size = NSSize(width: upright.width * scaleFactor, height: upright.height * scaleFactor)
        return convert(NSRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height), to: p)
    }

    /// Where a new overlay goes: centred on the last click (if recent and on a page), else the middle of
    /// the visible part of the current page. Kept inside the page.
    func placement(upright: CGSize) -> (page: Int, rect: CGRect, rotation: Int)? {
        guard let doc = document else { return nil }
        var pageIndex: Int
        var center: CGPoint
        if let last = lastClick, Date().timeIntervalSince(last.time) < 600, last.page < doc.pageCount {
            pageIndex = last.page
            center = last.point
        } else {
            let mid = NSPoint(x: bounds.midX, y: bounds.midY)
            guard let page = self.page(for: mid, nearest: true) else { return nil }
            pageIndex = doc.index(for: page)
            center = convert(mid, to: page)
        }
        guard let page = doc.page(at: pageIndex) else { return nil }
        let rotation = page.rotation
        let size = PageGeometry.userSize(ofUpright: upright, rotation: rotation)
        let box = page.bounds(for: .cropBox)
        var rect = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        rect.origin.x = min(max(rect.minX, box.minX), max(box.maxX - rect.width, box.minX))
        rect.origin.y = min(max(rect.minY, box.minY), max(box.maxY - rect.height, box.minY))
        return (pageIndex, rect, rotation)
    }

    @objc private func geometryChanged() {
        editor?.commit()
        layoutChrome()
    }

    func layoutChrome() {
        guard let dv = documentView else { return }
        for chrome in [selectionChrome, hoverChrome, dropChrome, outlineChrome, itemChrome] where chrome.superview !== dv {
            chrome.removeFromSuperview()
            dv.addSubview(chrome)
        }
        if let id = selectedID, editingOverlay != id, let ov = session?.overlay(id) ?? annotationsByID[id]?.overlay,
           let r = viewRect(liveRect(id) ?? ov.rect, page: ov.page), let d = docViewRect(r) {
            selectionChrome.frame = d.insetBy(dx: -SelectionChrome.handle / 2, dy: -SelectionChrome.handle / 2)
            selectionChrome.isHidden = false
            selectionChrome.needsDisplay = true
        } else {
            selectionChrome.isHidden = true
        }
        if let item = selectedItem, lift == nil, let shown = session?.currentRect(of: item), let r = displayViewRect(shown, page: item.page),
           let d = docViewRect(r) {
            itemChrome.frame = d.insetBy(dx: -SelectionChrome.handle / 2 - 3, dy: -SelectionChrome.handle / 2 - 3)
            itemChrome.isHidden = false
        } else {
            itemChrome.isHidden = true
        }
        if let outlined, let r = viewRect(outlined.rect, page: outlined.page), let d = docViewRect(r) {
            outlineChrome.frame = d.insetBy(dx: -6, dy: -6)
            outlineChrome.isHidden = false
        } else {
            outlineChrome.isHidden = true
        }
    }

    /// Outlines a spot (a field, an edited line) while the person hovers its row in a panel.
    func outline(_ rect: CGRect?, page: Int) {
        outlined = rect.map { ($0, page) }
        layoutChrome()
    }

    /// Rings a spot for a moment: a temporary view over the page, never an annotation, so it can't end
    /// up in a saved file.
    func flash(_ rect: CGRect, page: Int) {
        guard let r = viewRect(rect, page: page), let d = docViewRect(r), let dv = documentView else { return }
        let ring = RingView(frame: d.insetBy(dx: -8, dy: -8))
        dv.addSubview(ring)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.4
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            ring.animator().alphaValue = 1
        }, completionHandler: {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                NSAnimationContext.runAnimationGroup({ $0.duration = 0.4; ring.animator().alphaValue = 0 },
                                                     completionHandler: { DispatchQueue.main.async { ring.removeFromSuperview() } })
            }
        })
    }

    /// Shows an overlay as it would be, without changing the session (a slider being dragged).
    func previewOverlay(_ overlay: Overlay) { preview(overlay) }

    var currentPageIndex: Int {
        guard let doc = document, let page = currentPage else { return 0 }
        return doc.index(for: page)
    }

    // MARK: dropping items from the sidebar

    private func dropPoint(_ sender: NSDraggingInfo) -> (page: Int, point: CGPoint)? {
        let p = convert(sender.draggingLocation, from: nil)
        guard let doc = document, let page = page(for: p, nearest: true) else { return nil }
        return (doc.index(for: page), convert(p, to: page))
    }

    private func updateDrop(_ sender: NSDraggingInfo, _ item: PlaceItem) {
        guard let (page, point) = dropPoint(sender) else { return dropChrome.isHidden = true }
        layoutChrome()
        let rect: CGRect
        if let target = placeTarget?(item, page, point) {
            rect = target
        } else {
            let upright = placeSize?(item) ?? CGSize(width: 120, height: 30)
            let rotation = document?.page(at: page)?.rotation ?? 0
            let size = PageGeometry.userSize(ofUpright: upright, rotation: rotation)
            rect = CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
        }
        guard let r = viewRect(rect, page: page), let d = docViewRect(r) else { return }
        dropChrome.frame = d.insetBy(dx: -4, dy: -4)
        dropChrome.isHidden = false
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let item = PlaceItem.from(sender.draggingPasteboard) else { return super.draggingEntered(sender) }
        updateDrop(sender, item)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let item = PlaceItem.from(sender.draggingPasteboard) else { return super.draggingUpdated(sender) }
        updateDrop(sender, item)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        if let sender, PlaceItem.from(sender.draggingPasteboard) == nil { return super.draggingExited(sender) }
        dropChrome.isHidden = true
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        PlaceItem.from(sender.draggingPasteboard) != nil || super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let item = PlaceItem.from(sender.draggingPasteboard) else { return super.performDragOperation(sender) }
        dropChrome.isHidden = true
        PlaceItem.dragging = nil
        if editsHeld() { onHeld?(); return false }
        guard let (page, point) = dropPoint(sender) else { return false }
        lastClick = (page, point, Date())
        onPlaceItem?(item, page, point)
        return true
    }

    private func liveRect(_ id: UUID) -> CGRect? { annotationsByID[id]?.overlay.rect }

    private func handle(at point: NSPoint, for overlay: Overlay) -> NSPoint? {
        guard let r = viewRect(overlay.rect, page: overlay.page) else { return nil }
        let corners = SelectionChrome.corners(of: r)
        for (i, c) in corners.enumerated() where hypot(c.x - point.x, c.y - point.y) <= SelectionChrome.handle {
            return corners[3 - i]   // the opposite corner stays put
        }
        return nil
    }

    // MARK: mouse

    /// PDFKit's menu, with "Explain with Ask AI" first when text is selected.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        let selected = (currentSelection?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selected.isEmpty, onExplainSelection != nil else { return menu }
        let item = NSMenuItem(title: "Explain with Ask AI", action: #selector(explainFromMenu(_:)), keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        menu.insertItem(item, at: 0)
        menu.insertItem(.separator(), at: 1)
        return menu
    }

    @objc private func explainFromMenu(_ sender: Any?) { onExplainSelection?() }

    override func mouseDown(with event: NSEvent) {
        if let editor { editor.commit() }
        let p = convert(event.locationInWindow, from: nil)
        guard let session, let doc = document, let page = page(for: p, nearest: false) else {
            select(nil)
            return super.mouseDown(with: event)
        }
        let index = doc.index(for: page)
        let pt = convert(p, to: page)
        if editsHeld() {
            // Scrolling, selecting text and form fields still work; anything that starts a change waits.
            let starts: Bool = if case .select = tool { page.annotation(at: pt) is OverlayAnnotation } else { true }
            if starts { onHeld?(); return }
            return super.mouseDown(with: event)
        }
        lastClick = (index, pt, Date())
        if case .place(let item) = tool {
            select(nil)
            tool = .select
            onPlaceItem?(item, index, pt)
            return
        }

        if let id = selectedID, let ov = session.overlay(id), let anchor = handle(at: p, for: ov),
           let r = viewRect(ov.rect, page: ov.page) {
            drag = .resize(ov, anchor: anchor, viewSize: r.size)
            return
        }
        if let ov = overlay(at: pt, page: index) {
            selectedItem = nil
            select(ov.id)
            if event.clickCount >= 2, ov.textBox != nil { return beginEditing(ov) }
            drag = .move(ov, start: p)
            return
        }
        // Form fields keep working with every tool.
        if let hit = page.annotation(at: pt), hit.type == "Widget" || hit.type == PDFAnnotationSubtype.widget.rawValue {
            select(nil)
            return super.mouseDown(with: event)
        }
        switch tool {
        case .textBox:
            select(nil)
            tool = .select
            onPlaceTextBox?(index, pt)
        case .editText:
            select(nil)
            selectedItem = nil
            if let info = session.pageInfo(index), let hit = session.item(at: pt.applying(info.toDisplay), page: index) {
                // Decided on mouse up: a drag moves it, a click edits text or selects the piece.
                drag = .item(hit.item, shown: hit.rect, start: p, lifted: false)
            } else if let info = session.pageInfo(index), let target = session.editTarget(at: pt.applying(info.toDisplay), page: index) {
                beginEditing(target.block, edit: target.edit, offset: target.offset, page: index, info: info)
            } else if session.blocks(onPage: index).isEmpty, session.items(onPage: index).isEmpty {
                onMessage?("This page is a scan, so it has no text to edit. Use a text box with a white background to cover and retype: Save Copy removes what's under it.")
            }
        case .select, .place:
            select(nil)
            selectedItem = nil
            super.mouseDown(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag, let doc = document else { return super.mouseDragged(with: event) }
        let p = convert(event.locationInWindow, from: nil)
        switch drag {
        case .move(let ov, let start):
            guard let page = doc.page(at: ov.page) else { return }
            let a = convert(start, to: page), b = convert(p, to: page)
            var rect = ov.rect.offsetBy(dx: b.x - a.x, dy: b.y - a.y)
            let box = page.bounds(for: .cropBox)
            rect.origin.x = min(max(rect.minX, box.minX - rect.width / 2), box.maxX - rect.width / 2)
            rect.origin.y = min(max(rect.minY, box.minY - rect.height / 2), box.maxY - rect.height / 2)
            var moved = ov
            moved.rect = rect
            preview(moved)
        case .resize(let ov, let anchor, let size):
            guard let page = doc.page(at: ov.page) else { return }
            let scale = max(abs(p.x - anchor.x) / max(size.width, 1), abs(p.y - anchor.y) / max(size.height, 1))
            let w = max(size.width * scale, 12), h = max(size.height * scale, 12 * size.height / max(size.width, 1))
            let r = NSRect(x: p.x < anchor.x ? anchor.x - w : anchor.x, y: p.y < anchor.y ? anchor.y - h : anchor.y, width: w, height: h)
            preview(ov.resized(to: convert(r, to: page)))
        case .item(let item, let shown, let start, let lifted):
            if !lifted {
                guard hypot(p.x - start.x, p.y - start.y) >= 3 else { return }
                beginLift(item, shown: shown)
                self.drag = .item(item, shown: shown, start: start, lifted: true)
            }
            let padded = shown.insetBy(dx: -PageItems.padding, dy: -PageItems.padding)
            guard let lift, let r = displayViewRect(padded, page: item.page) else { return }
            let delta = clampedDelta(for: item, shown: shown, from: start, to: p)
            if let d = docViewRect(r.offsetBy(dx: delta.view.width, dy: delta.view.height)) { lift.image.frame = d }
            autoscroll(with: event)
        }
    }

    /// How far a dragged piece goes, in view and display space, kept so at least half of it stays on the page.
    private func clampedDelta(for item: PageItem, shown: CGRect, from start: NSPoint,
                              to p: NSPoint) -> (view: CGSize, display: CGSize) {
        guard let page = document?.page(at: item.page), let info = session?.pageInfo(item.page),
              let moved = displayDelta(from: start, to: p, page: item.page) else { return (.zero, .zero) }
        var dx = moved.width, dy = moved.height
        let size = info.displaySize
        dx = min(max(dx, -shown.midX), size.width - shown.midX)
        dy = min(max(dy, -shown.midY), size.height - shown.midY)
        let display = CGSize(width: dx, height: dy)
        // Back to the view: through user space, as a vector.
        let user = CGPoint(x: dx, y: dy).applying(CGAffineTransform(a: info.toUserSpace.a, b: info.toUserSpace.b,
                                                                       c: info.toUserSpace.c, d: info.toUserSpace.d, tx: 0, ty: 0))
        let o = convert(NSPoint.zero, from: page), v = convert(NSPoint(x: user.x, y: user.y), from: page)
        return (CGSize(width: v.x - o.x, height: v.y - o.y), display)
    }

    /// How far apart two view points are in display space on `page`: through user space, so it's right on pages
    /// turned in the viewer (display space is the original page's, without the turn).
    private func displayDelta(from a: NSPoint, to b: NSPoint, page index: Int) -> CGSize? {
        guard let page = document?.page(at: index), let info = session?.pageInfo(index) else { return nil }
        let p = convert(a, to: page).applying(info.toDisplay), q = convert(b, to: page).applying(info.toDisplay)
        return CGSize(width: q.x - p.x, height: q.y - p.y)
    }

    /// Picks a piece up: a picture of it to drag, and blank paper where it was.
    private func beginLift(_ item: PageItem, shown: CGRect) {
        guard let dv = documentView, let page = document?.page(at: item.page),
              let r = displayViewRect(shown.insetBy(dx: -PageItems.padding, dy: -PageItems.padding), page: item.page),
              let d = docViewRect(r), let info = session?.pageInfo(item.page) else { return }
        endLift()
        hoverChrome.isHidden = true
        let userRect = shown.insetBy(dx: -PageItems.padding, dy: -PageItems.padding).applying(info.toUserSpace)
        let drawRect = userRect.applying(page.transform(for: .cropBox))
        let image = NSImage(size: d.size, flipped: false) { dst in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.scaleBy(x: dst.width / max(drawRect.width, 1), y: dst.height / max(drawRect.height, 1))
            ctx.translateBy(x: -drawRect.minX, y: -drawRect.minY)
            page.draw(with: .cropBox, to: ctx)
            return true
        }
        let cover = NSView(frame: d)
        cover.wantsLayer = true
        cover.layer?.backgroundColor = CGColor(gray: 1, alpha: 1)   // the paper
        let view = NSImageView(frame: d)
        view.image = image
        view.imageScaling = .scaleAxesIndependently
        view.wantsLayer = true
        view.alphaValue = 0.9
        view.shadow = NSShadow()
        view.layer?.shadowOpacity = 0.25
        view.layer?.shadowRadius = 6
        view.layer?.shadowOffset = CGSize(width: 0, height: -2)
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
        view.layer?.borderWidth = 1
        dv.addSubview(cover)
        dv.addSubview(view)
        lift = (view, cover, UUID())
        itemChrome.isHidden = true
        NSCursor.closedHand.set()
    }

    private func endLift() {
        guard let lift else { return }
        lift.image.removeFromSuperview()
        lift.cover.removeFromSuperview()
        self.lift = nil
        layoutChrome()
    }

    override func mouseUp(with event: NSEvent) {
        guard let drag else { return super.mouseUp(with: event) }
        if editsHeld() {
            // The pages were rearranged mid-drag: put it back rather than write an old page number.
            cancelDrag()
            onHeld?()
            return
        }
        self.drag = nil
        let (original, name): (Overlay, String)
        switch drag {
        case .move(let ov, _): (original, name) = (ov, "Move")
        case .resize(let ov, _, _): (original, name) = (ov, "Resize")
        case .item(let item, let shown, let start, let lifted):
            return finishItem(item, shown: shown, start: start, lifted: lifted, at: convert(event.locationInWindow, from: nil))
        }
        if let live = annotationsByID[original.id]?.overlay, live != original {
            session?.update(live, actionName: name)
        }
    }

    private func finishItem(_ item: PageItem, shown: CGRect, start: NSPoint, lifted: Bool, at p: NSPoint) {
        guard let session else { return endLift() }
        if lifted {
            let delta = clampedDelta(for: item, shown: shown, from: start, to: p).display
            guard abs(delta.width) >= 0.5 || abs(delta.height) >= 0.5 else { return endLift() }
            selectedItem = item
            session.move(item, by: delta)
            // The picture stays put until the rebuilt page replaces it; if that fails, don't leave it behind.
            if let token = lift?.token {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                    if self?.lift?.token == token { self?.endLift() }
                }
            }
            return
        }
        // A click: text opens for editing, anything else is selected.
        guard let page = document?.page(at: item.page), let info = session.pageInfo(item.page) else { return }
        let point = convert(start, to: page).applying(info.toDisplay)
        if item.kind == .text, let target = session.editTarget(at: point, page: item.page) {
            beginEditing(target.block, edit: target.edit, offset: target.offset, page: item.page, info: info)
        } else {
            selectedItem = item
            window?.makeFirstResponder(self)
        }
    }

    /// Drops a drag in progress, putting what it moved back: a new document's page numbers may not be the ones
    /// it started on, so it must never be finished with them.
    private func cancelDrag() {
        guard let drag else { return }
        self.drag = nil
        switch drag {
        case .move(let ov, _), .resize(let ov, _, _): preview(ov)
        case .item: endLift()
        }
    }

    private func preview(_ overlay: Overlay) {
        guard let a = annotationsByID[overlay.id] else { return }
        a.update(overlay)
        if let page = a.page { annotationsChanged(on: page) }
        layoutChrome()
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard tool == .editText, editor == nil, !editsHeld(), let session, let doc = document else { return }
        let p = convert(event.locationInWindow, from: nil)
        guard let page = page(for: p, nearest: false) else { return hoverChrome.isHidden = true }
        let index = doc.index(for: page)
        let pt = convert(p, to: page)
        if overlay(at: pt, page: index) == nil, let info = session.pageInfo(index),
           let hit = session.item(at: pt.applying(info.toDisplay), page: index) {
            if hit.item != selectedItem, let r = displayViewRect(hit.rect, page: index), let d = docViewRect(r) {
                hoverChrome.frame = d.insetBy(dx: -6, dy: -4)
                hoverChrome.isHidden = false
                if hoverChrome.superview !== documentView { layoutChrome() }
            } else {
                hoverChrome.isHidden = true
            }
            (hit.item.kind == .text ? NSCursor.iBeam : NSCursor.openHand).set()
        } else {
            hoverChrome.isHidden = true
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if tool == .textBox { addCursorRect(bounds, cursor: .iBeam) }
        if case .place = tool { addCursorRect(bounds, cursor: .crosshair) }
    }

    // MARK: keyboard

    override func keyDown(with event: NSEvent) {
        if editsHeld(), selectedItem != nil || selectedID != nil {
            onHeld?()
            return
        }
        if let item = selectedItem, let session, selectedID == nil {
            switch event.keyCode {
            case 51, 117: // Delete, Forward Delete
                selectedItem = nil
                return session.delete(item)
            case 53: // Escape
                selectedItem = nil
                return
            case 123, 124, 125, 126: // arrows nudge by 1 pt (10 with Shift), as the page is shown, turned or not
                let step = (event.modifierFlags.contains(.shift) ? 10 : 1) * scaleFactor
                let o = NSPoint(x: bounds.midX, y: bounds.midY)
                let to: NSPoint = switch event.keyCode {
                case 123: NSPoint(x: o.x - step, y: o.y)
                case 124: NSPoint(x: o.x + step, y: o.y)
                case 125: NSPoint(x: o.x, y: o.y - step)   // the view's y goes up
                default: NSPoint(x: o.x, y: o.y + step)
                }
                guard let d = displayDelta(from: o, to: to, page: item.page) else { return }
                // Whole points: the conversion leaves rounding noise.
                let snap = { (v: CGFloat) in (v * 1000).rounded() / 1000 }
                return session.move(item, by: CGSize(width: snap(d.width), height: snap(d.height)))
            default:
                break
            }
        }
        guard let id = selectedID, let session, let ov = session.overlay(id) else {
            if event.keyCode == 53, tool != .select { tool = .select; return }
            return super.keyDown(with: event)
        }
        switch event.keyCode {
        case 51, 117: // Delete, Forward Delete
            session.remove(id)
        case 53: // Escape
            select(nil)
        case 36, 76: // Return: edit a text box
            if ov.textBox != nil { beginEditing(ov) }
        case 123, 124, 125, 126: // arrows nudge by 1 pt (10 with Shift), as the page is shown
            let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
            guard let r = viewRect(ov.rect, page: ov.page), let page = document?.page(at: ov.page) else { return }
            let s = step * scaleFactor
            let d: (CGFloat, CGFloat) = switch event.keyCode {
            case 123: (-s, 0)
            case 124: (s, 0)
            case 125: (0, -s)
            default: (0, s)
            }
            var moved = ov
            moved.rect = convert(r.offsetBy(dx: d.0, dy: d.1), to: page)
            session.update(moved, actionName: "Move")
        default:
            super.keyDown(with: event)
        }
    }

    // MARK: inline editing

    /// Types into a text box overlay. A new box (`isNew`) only becomes an undo step once it has text.
    func beginEditing(_ ov: Overlay, isNew: Bool = false) {
        guard let box = ov.textBox, let r = viewRect(ov.rect, page: ov.page), let frame = docViewRect(r),
              let a = annotationsByID[ov.id], let pdfPage = document?.page(at: ov.page) else { return }
        editor?.commit()
        editingOverlay = ov.id
        layoutChrome()
        a.hidesText = true
        if let page = a.page { annotationsChanged(on: page) }
        let font = NSFont(name: box.fontName, size: box.fontSize * scaleFactor) ?? .systemFont(ofSize: box.fontSize * scaleFactor)
        let inset = TextBox.padding * scaleFactor
        let editorFrame = frame.insetBy(dx: inset, dy: inset)
        // In page space: the view may scroll while typing.
        let topLeft = convert(NSPoint(x: r.minX, y: r.maxY), to: pdfPage)
        let ed = InlineTextEditor.make(frame: editorFrame, text: box.text, font: font, color: NSColor(cgColor: box.ink.cgColor) ?? .black,
                                       opaque: false, fixedWidth: nil)
        let id = ov.id
        let finish: (String?) -> Void = { [weak self] text in
            guard let self, let session = self.session, var current = session.overlay(id) else { return }
            self.editingOverlay = nil
            a.hidesText = false
            defer {
                if let page = a.page { self.annotationsChanged(on: page) }
                self.layoutChrome()
                self.window?.makeFirstResponder(self)
            }
            let blank = current.textBox?.whiteBackground == false
            if isNew, (text ?? "").isEmpty, blank { return session.discardDraft(id) }
            guard let text else { return isNew ? session.commitDraft(current) : () }
            if text.isEmpty, blank { return session.remove(id, actionName: "Delete") }
            guard var b = current.textBox else { return }
            b.text = text
            current.kind = .text(b)
            if let page = self.document?.page(at: current.page),
               let rect = self.pageRect(topLeft: self.convert(topLeft, from: page), upright: b.naturalSize, page: current.page) {
                current.rect = rect
            }
            if isNew { session.commitDraft(current) } else if b.text != box.text { session.update(current, actionName: "Typing") }
        }
        ed.onCommit = { finish($0) }
        ed.onCancel = { finish(nil) }
        documentView?.addSubview(ed)
        ed.fitToText()
        editor = ed
        window?.makeFirstResponder(ed)
        ed.selectAll(nil)
    }

    /// Opens the editor over text already in the PDF.
    private func beginEditing(_ block: TextBlock, edit: TextEdit?, offset: CGSize, page: Int, info: MuPDFDocument.PageInfo) {
        guard let session else { return }
        guard !block.sideways else { return onMessage?(TextBlock.sidewaysMessage) ?? () }
        selectedItem = nil
        let laid = edit.map { TextLayout.layout($0) }
        let display = (laid?.rect ?? block.rect).offsetBy(dx: offset.width, dy: offset.height)
        guard let r = viewRect(display.applying(info.toUserSpace), page: page), let frame = docViewRect(r) else { return }
        hoverChrome.isHidden = true
        let size = (laid?.fontSize ?? block.fontSize) * scaleFactor
        let font = NSFont(name: block.fontName, size: size) ?? .systemFont(ofSize: size)
        let pad: CGFloat = 2
        let ed = InlineTextEditor.make(frame: frame.insetBy(dx: -pad, dy: -pad), text: edit?.text ?? block.text, font: font,
                                       color: NSColor(cgColor: block.color) ?? .black, opaque: true,
                                       fixedWidth: max(frame.width, font.pointSize * 3) + pad * 2)
        ed.textContainerInset = NSSize(width: pad, height: pad)
        let paragraph = NSMutableParagraphStyle()
        let pitch = (laid?.lineHeight ?? block.lineHeight) * scaleFactor
        paragraph.minimumLineHeight = pitch
        paragraph.maximumLineHeight = pitch
        ed.defaultParagraphStyle = paragraph
        ed.textStorage?.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: ed.string.utf16.count))
        ed.typingAttributes[.paragraphStyle] = paragraph
        ed.wantsLayer = true
        ed.layer?.borderColor = NSColor.controlAccentColor.cgColor
        ed.layer?.borderWidth = 1.5
        ed.layer?.cornerRadius = 2
        ed.fitToText()
        ed.onCommit = { [weak self, weak session] text in
            session?.commitText(text, for: block, editing: edit)
            self?.window?.makeFirstResponder(self)
        }
        ed.onCancel = { [weak self] in self?.window?.makeFirstResponder(self) }
        documentView?.addSubview(ed)
        ed.fitToText()
        editor = ed
        window?.makeFirstResponder(ed)
    }

    var isEditingText: Bool { editor != nil }

    func commitEditing() { editor?.commit() }
}

/// The ring `flash` draws around a spot.
private final class RingView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        alphaValue = 0
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 6, yRadius: 6)
        NSColor.controlAccentColor.withAlphaComponent(0.12).setFill()
        path.fill()
        path.lineWidth = 2.5
        NSColor.controlAccentColor.setStroke()
        path.stroke()
    }
}

/// Reads and writes form values on PDFKit's widgets (field name → value; checkboxes "Off" or their
/// on-state, radio groups the selected button's on-state).
enum FormBridge {
    static func isWidget(_ a: PDFAnnotation) -> Bool {
        a.type == "Widget" || a.type == PDFAnnotationSubtype.widget.rawValue || a.fieldName != nil && !(a is OverlayAnnotation)
    }

    /// What a field is called on screen: its tooltip, else its name with underscores as spaces.
    static func label(_ a: PDFAnnotation) -> String {
        if let tip = a.toolTip, !tip.isEmpty { return tip }
        return (a.fieldName ?? "").replacingOccurrences(of: "_", with: " ")
    }

    static func values(in doc: PDFDocument) -> [String: String] {
        var values: [String: String] = [:]
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            for a in page.annotations where isWidget(a) {
                guard let name = a.fieldName, !name.isEmpty else { continue }
                switch a.widgetFieldType {
                case .text, .choice:
                    // Several widgets can share one field; a filled-in one wins over an empty copy.
                    let v = a.widgetStringValue ?? ""
                    if !v.isEmpty || values[name] == nil { values[name] = v }
                case .button:
                    let on = a.buttonWidgetState == .onState
                    let state = a.buttonWidgetStateString.isEmpty ? "Yes" : a.buttonWidgetStateString
                    // Boxes sharing a name each have their own value (Acrobat's "pick one" check boxes, radio
                    // buttons): the field's value is the ticked one's, whichever box comes last.
                    switch a.widgetControlType {
                    case .checkBoxControl, .radioButtonControl:
                        if on { values[name] = state } else if values[name] == nil { values[name] = "Off" }
                    default: break
                    }
                default:
                    break
                }
            }
        }
        return values
    }

    static func apply(_ values: [String: String], to page: PDFPage) {
        for a in page.annotations where isWidget(a) {
            guard let name = a.fieldName, let value = values[name] else { continue }
            switch a.widgetFieldType {
            case .text, .choice:
                if a.widgetStringValue != value { a.widgetStringValue = value }
            case .button:
                // Only the box whose own value it is: with several boxes under one name, "on" for any value
                // would tick them all.
                let state = a.buttonWidgetStateString.isEmpty ? "Yes" : a.buttonWidgetStateString
                let on = value == state
                if a.buttonWidgetState != (on ? .onState : .offState) { a.buttonWidgetState = on ? .onState : .offState }
            default:
                break
            }
        }
    }

    /// Values that differ from `baseline`.
    static func changes(_ current: [String: String], from baseline: [String: String]) -> [String: String] {
        current.filter { baseline[$0.key] != $0.value }
    }
}

// MARK: links inside the PDF

/// Which links a document may open. A PDF is someone else's file: an invisible link over the whole page
/// mustn't open a tracker, a `file://` app or another app's URL scheme on your first click.
enum DocumentLink {
    enum Decision: Equatable { case ask, refuse }

    static func decision(for url: URL) -> Decision {
        switch url.scheme?.lowercased() {
        case "http", "https", "mailto": .ask
        default: .refuse
        }
    }
}

/// The PDF view's delegate: asks before following a link in the document. A separate object, because
/// PDFView passes some delegate calls to its delegate and a view that is its own delegate loops forever.
final class LinkGuard: NSObject, PDFViewDelegate {
    nonisolated func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        // PDFKit calls this on the main thread, from the click.
        MainActor.assumeIsolated { (sender as? StitchPDFView)?.confirmOpening(url) }
    }
}

extension StitchPDFView {
    fileprivate func confirmOpening(_ url: URL) {
        guard DocumentLink.decision(for: url) == .ask else {
            onMessage?("Stitch doesn't open “\(url.scheme ?? "unknown")” links from documents")
            return
        }
        let alert = NSAlert()
        alert.messageText = "Open this link from the PDF?"
        alert.informativeText = url.absoluteString
        alert.addButton(withTitle: "Open")
        alert.addButton(withTitle: "Cancel")
        let open = { NSWorkspace.shared.open(url) }
        if let window {
            alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { _ = open() } }
        } else if alert.runModal() == .alertFirstButtonReturn {
            _ = open()
        }
    }
}
