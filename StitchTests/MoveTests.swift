import AppKit
import CoreText
import PDFKit
import XCTest
@testable import Stitch

/// Moving and removing pieces of a page (text, images, drawings) while editing.
final class MoveTests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    // MARK: fixture

    /// Like a formula sheet: two headings on one line, a picture formula (solid red), and a drawn formula
    /// (letters over a fraction bar, in a frame).
    private func formulaSheet(_ name: String) -> URL {
        let url = fx.url(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        fx.draw("Sample Mean                              Standard Deviation", in: ctx, at: CGPoint(x: 72, y: 700), size: 14)
        ctx.draw(solid(red: true), in: CGRect(x: 72, y: 550, width: 100, height: 50))
        fx.draw("x", in: ctx, at: CGPoint(x: 96, y: 412), size: 14)
        fx.draw("n", in: ctx, at: CGPoint(x: 96, y: 388), size: 14)
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 1))
        ctx.setLineWidth(1)
        ctx.stroke(CGRect(x: 80, y: 404, width: 30, height: 0.01))   // the fraction bar
        ctx.stroke(CGRect(x: 70, y: 380, width: 60, height: 52))    // the frame
        ctx.endPDFPage()
        ctx.closePDF()
        return url
    }

    private func solid(red: Bool) -> CGImage {
        let ctx = CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(red ? CGColor(red: 1, green: 0, blue: 0, alpha: 1) : CGColor(gray: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        return ctx.makeImage()!
    }

    /// The page drawn at 1 pt per pixel; `pixel(x, y)` takes display coordinates (y down).
    private func render(_ url: URL) throws -> (Int, Int) -> (r: UInt8, g: UInt8, b: UInt8) {
        let page = try XCTUnwrap(CGPDFDocument(url as CFURL)?.page(at: 1))
        let w = 612, h = 792
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.drawPDFPage(page)
        let data = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
        let bytes = Array(UnsafeBufferPointer(start: data, count: w * h * 4))
        return { x, y in
            let i = (y * w + x) * 4
            return (bytes[i], bytes[i + 1], bytes[i + 2])
        }
    }

    private func items(_ url: URL) throws -> [PageItem] {
        let doc = try MuPDFDocument(url: url)
        let info = try doc.pageInfo(0)
        return PageItems.items(chars: try doc.chars(onPage: 0), objects: try doc.objects(onPage: 0), page: 0,
                               pageSize: info.displaySize)
    }

    // MARK: finding pieces

    func testItemsSplitColumnsAndKeepFormulasWhole() throws {
        let items = try items(formulaSheet("Sheet.pdf"))
        let texts = items.filter { $0.kind == .text }.map(\.text)
        XCTAssertTrue(texts.contains("Sample Mean"), "\(texts)")
        XCTAssertTrue(texts.contains("Standard Deviation"), "\(texts)")
        let image = try XCTUnwrap(items.first { $0.kind == .image })
        // Drawn at y 550…600 from the bottom of a 792 pt page.
        XCTAssertEqual(image.rect.minX, 72, accuracy: 1)
        XCTAssertEqual(image.rect.minY, 192, accuracy: 1)
        XCTAssertEqual(image.rect.width, 100, accuracy: 1)
        // The drawn formula is one piece: its letters, bar and frame together.
        let drawing = try XCTUnwrap(items.first { $0.kind == .drawing })
        XCTAssertEqual(drawing.rect.minX, 69.5, accuracy: 1.5)
        XCTAssertEqual(drawing.rect.maxX, 130.5, accuracy: 1.5)
        XCTAssertFalse(items.contains { $0.kind == .text && ($0.text == "x" || $0.text == "n") }, "\(items)")
    }

    func testParagraphLinesAreOnePiece() throws {
        let url = fx.url("Para.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        fx.draw("The critical value comes from the table", in: ctx, at: CGPoint(x: 72, y: 700), size: 12)
        fx.draw("with the degrees of freedom shown.", in: ctx, at: CGPoint(x: 72, y: 686), size: 12)
        ctx.endPDFPage()
        ctx.closePDF()
        let texts = try items(url).filter { $0.kind == .text }
        XCTAssertEqual(texts.count, 1, "\(texts.map(\.text))")
    }

    // MARK: moving

    func testMovingAPictureFormulaMovesItAndLeavesNothingBehind() throws {
        let src = formulaSheet("Sheet.pdf")
        let image = try XCTUnwrap(try items(src).first { $0.kind == .image })
        let doc = try MuPDFDocument(url: src)
        try PageItems.apply([PageMove(page: 0, source: image.rect, offset: CGSize(width: 300, height: -40))], edits: [], to: doc)
        let out = fx.url("moved.pdf")
        try doc.save(to: out)

        let pixel = try render(out)
        let old = pixel(Int(image.rect.midX), Int(image.rect.midY))
        XCTAssertGreaterThan(old.g, 240, "where it was is blank paper")
        let new = pixel(Int(image.rect.midX) + 300, Int(image.rect.midY) - 40)
        XCTAssertGreaterThan(new.r, 200)
        XCTAssertLessThan(new.g, 60, "it's drawn where it went")
        // Everything else is untouched.
        let text = try XCTUnwrap(PDFDocument(url: out)?.page(at: 0)?.string)
        XCTAssertTrue(text.contains("Sample Mean"))
        XCTAssertTrue(text.contains("Standard Deviation"))
    }

    func testMovedTextIsStillTextAndItsNeighbourStays() throws {
        let src = formulaSheet("Sheet.pdf")
        let heading = try XCTUnwrap(try items(src).first { $0.text == "Standard Deviation" })
        let doc = try MuPDFDocument(url: src)
        try PageItems.apply([PageMove(page: 0, source: heading.rect, offset: CGSize(width: -100, height: 300))], edits: [], to: doc)
        let out = fx.url("moved.pdf")
        try doc.save(to: out)

        let after = try MuPDFDocument(url: out)
        let blocks = TextLayout.blocks(from: try after.chars(onPage: 0), page: 0)
        let moved = try XCTUnwrap(blocks.first { $0.text.contains("Standard Deviation") }, "\(blocks.map(\.text))")
        XCTAssertEqual(moved.rect.minX, heading.rect.minX - 100, accuracy: 1.5)
        XCTAssertEqual(moved.rect.minY, heading.rect.minY + 300, accuracy: 1.5)
        let left = try XCTUnwrap(blocks.first { $0.text.contains("Sample Mean") })
        XCTAssertEqual(left.rect.minY, heading.rect.minY, accuracy: 1.5, "the other heading didn't move")
        XCTAssertFalse(left.text.contains("Standard"))
    }

    func testMovingADrawnFormulaKeepsItsVectors() throws {
        let src = formulaSheet("Sheet.pdf")
        let formula = try XCTUnwrap(try items(src).first { $0.kind == .drawing })
        let doc = try MuPDFDocument(url: src)
        try PageItems.apply([PageMove(page: 0, source: formula.rect, offset: CGSize(width: 250, height: 0))], edits: [], to: doc)
        let out = fx.url("moved.pdf")
        try doc.save(to: out)

        let after = try MuPDFDocument(url: out)
        let objects = try after.objects(onPage: 0).filter { $0.kind == .drawing }
        XCTAssertFalse(objects.isEmpty)
        XCTAssertTrue(objects.allSatisfy { $0.box.minX > formula.rect.minX + 200 }, "every line went along: \(objects)")
        let letters = try after.chars(onPage: 0).filter {
            ($0.scalar == "x" || $0.scalar == "n") && $0.box.midY > formula.rect.minY && $0.box.midY < formula.rect.maxY
        }
        XCTAssertEqual(letters.count, 2)
        XCTAssertTrue(letters.allSatisfy { $0.box.minX > formula.rect.minX + 200 })
    }

    func testDeletingAPieceRemovesOnlyThatPiece() throws {
        let src = formulaSheet("Sheet.pdf")
        let image = try XCTUnwrap(try items(src).first { $0.kind == .image })
        let doc = try MuPDFDocument(url: src)
        try PageItems.apply([PageMove(page: 0, source: image.rect, offset: .zero, deleted: true)], edits: [], to: doc)
        let out = fx.url("deleted.pdf")
        try doc.save(to: out)
        let pixel = try render(out)
        XCTAssertGreaterThan(pixel(Int(image.rect.midX), Int(image.rect.midY)).g, 240)
        XCTAssertTrue(try MuPDFDocument(url: out).objects(onPage: 0).allSatisfy { $0.kind != .image || $0.box.width < 1 })
        XCTAssertTrue(PDFDocument(url: out)?.page(at: 0)?.string?.contains("Sample Mean") ?? false)
    }

    func testPiecesCanSwapPlaces() throws {
        // Moving one piece onto where another was doesn't erase it: everything's lifted before anything lands.
        let src = formulaSheet("Sheet.pdf")
        let all = try items(src)
        let image = try XCTUnwrap(all.first { $0.kind == .image })
        let formula = try XCTUnwrap(all.first { $0.kind == .drawing })
        let doc = try MuPDFDocument(url: src)
        let down = CGSize(width: formula.rect.minX - image.rect.minX, height: formula.rect.minY - image.rect.minY)
        try PageItems.apply([
            PageMove(page: 0, source: image.rect, offset: down),
            PageMove(page: 0, source: formula.rect, offset: CGSize(width: 300, height: 0)),
        ], edits: [], to: doc)
        let out = fx.url("swapped.pdf")
        try doc.save(to: out)
        let pixel = try render(out)
        let landed = pixel(Int(formula.rect.minX + 20), Int(formula.rect.minY + 10))
        XCTAssertGreaterThan(landed.r, 200)
        XCTAssertLessThan(landed.g, 60)
        XCTAssertEqual(try MuPDFDocument(url: out).chars(onPage: 0).filter { $0.scalar == "x" }.count, 1)
    }

}

/// Moving in an open document: hit-testing, undo, and Edit Text finding moved text.
@MainActor
final class MoveSessionTests: XCTestCase {
    var fx: Fixtures!
    var sheet: URL!

    override func setUpWithError() throws {
        fx = try Fixtures()
        let url = fx.url("Sheet.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        fx.draw("Sample Mean                              Standard Deviation", in: ctx, at: CGPoint(x: 72, y: 700), size: 14)
        ctx.draw(fx.noise(width: 40, height: 20), in: CGRect(x: 72, y: 550, width: 100, height: 50))
        ctx.endPDFPage()
        ctx.closePDF()
        sheet = url
    }

    override func tearDown() { fx.cleanUp() }

    func testSessionMoveUndoAndEditingMovedText() async throws {
        let original: URL = sheet
        let before = try fx.digest(original)
        let session = try EditSession(original: original, password: nil)
        defer { session.close() }
        guard let heading = session.items(onPage: 0).first(where: { $0.text == "Sample Mean" }) else {
            return XCTFail("no heading in \(session.items(onPage: 0))")
        }
        guard let hit = session.item(at: CGPoint(x: heading.rect.midX, y: heading.rect.midY), page: 0) else {
            return XCTFail("nothing under the heading")
        }
        XCTAssertEqual(hit.item, heading)

        session.undoManager.groupsByEvent = false
        try await rebuilt(session) {
            grouped(session) { session.move(heading, by: CGSize(width: 0, height: 200)) }
        }
        XCTAssertEqual(session.moves.count, 1)
        XCTAssertEqual(session.history.entries.last?.summary, "Moved \(HistoryLog.quote("Sample Mean"))")
        XCTAssertTrue(session.hasUnsavedChanges(currentForm: [:]))
        // It's found where it is now, not where it was.
        let now = CGPoint(x: heading.rect.midX, y: heading.rect.midY + 200)
        XCTAssertEqual(session.item(at: now, page: 0)?.item, heading)
        XCTAssertNil(session.item(at: CGPoint(x: heading.rect.midX, y: heading.rect.midY), page: 0))
        // Edit Text finds the moved text too, and says how far it went.
        guard let target = session.editTarget(at: now, page: 0) else { return XCTFail("Edit Text missed the moved text") }
        XCTAssertTrue(target.block.text.contains("Sample Mean"))
        XCTAssertEqual(target.offset, CGSize(width: 0, height: 200))
        XCTAssertNil(session.editTarget(at: CGPoint(x: heading.rect.midX, y: heading.rect.midY), page: 0))
        // The working copy shows it moved; Save Copy gets the move too.
        let moved = try MuPDFDocument(url: session.workingCopy)
        let blocks = TextLayout.blocks(from: try moved.chars(onPage: 0), page: 0)
        guard let movedBlock = blocks.first(where: { $0.text.contains("Sample") }) else { return XCTFail("\(blocks)") }
        XCTAssertEqual(movedBlock.rect.minY, heading.rect.minY + 200, accuracy: 1.5)
        XCTAssertEqual(session.saveRequest(fallbackFolder: fx.dir).moves.count, 1)

        try await rebuilt(session) { session.undoManager.undo() }
        XCTAssertTrue(session.moves.isEmpty)

        // Moving it there and back again leaves nothing to save.
        try await rebuilt(session) { grouped(session) { session.move(heading, by: CGSize(width: 10, height: 0)) } }
        try await rebuilt(session) { grouped(session) { session.move(heading, by: CGSize(width: -10, height: 0)) } }
        XCTAssertTrue(session.moves.isEmpty)

        try await rebuilt(session) { grouped(session) { session.delete(heading) } }
        XCTAssertNil(session.item(at: CGPoint(x: heading.rect.midX, y: heading.rect.midY), page: 0))
        XCTAssertFalse(PDFDocument(url: session.workingCopy)?.page(at: 0)?.string?.contains("Sample Mean") ?? true)
        let after = try fx.digest(original)
        XCTAssertEqual(after, before, "the original is never written")
    }

    /// The real mouse path: press on a piece in the PDF view, drag it, let go.
    func testDraggingInThePDFViewMovesThePiece() async throws {
        let session = try EditSession(original: sheet, password: nil)
        defer { session.close() }
        guard let image = session.items(onPage: 0).first(where: { $0.kind == .image }),
              let info = session.pageInfo(0) else { return XCTFail("no image") }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 900), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = StitchPDFView(frame: NSRect(x: 0, y: 0, width: 700, height: 900))
        window.contentView = view
        view.session = session
        view.document = PDFDocument(url: session.workingCopy)
        view.autoScales = false
        view.scaleFactor = 1
        view.tool = .editText
        view.layoutDocumentView()
        guard let page = view.document?.page(at: 0) else { return XCTFail("no page") }
        let center = CGPoint(x: image.rect.midX, y: image.rect.midY).applying(info.toUserSpace)
        view.go(to: PDFDestination(page: page, at: center))
        func event(_ type: NSEvent.EventType, at pagePoint: CGPoint) -> NSEvent {
            let inView = view.convert(pagePoint, from: page)
            return NSEvent.mouseEvent(with: type, location: view.convert(inView, to: nil), modifierFlags: [], timestamp: 0,
                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                      pressure: 1)!
        }
        // 120 pt right and 80 pt up the page (user space) is 80 pt *up* as shown: display y goes down.
        let target = CGPoint(x: center.x + 120, y: center.y + 80)
        try await rebuilt(session) {
            grouped(session) {
                view.mouseDown(with: event(.leftMouseDown, at: center))
                view.mouseDragged(with: event(.leftMouseDragged, at: CGPoint(x: center.x + 40, y: center.y + 20)))
                view.mouseDragged(with: event(.leftMouseDragged, at: target))
                view.mouseUp(with: event(.leftMouseUp, at: target))
            }
        }
        guard let move = session.moves.first else { return XCTFail("nothing moved") }
        XCTAssertEqual(move.source, image.rect)
        XCTAssertEqual(move.offset.width, 120, accuracy: 1)
        XCTAssertEqual(move.offset.height, -80, accuracy: 1)
        XCTAssertEqual(view.selectedItem, image, "it stays selected for nudging")
        // Arrow keys nudge it, as the page is shown.
        grouped(session) {
            view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                windowNumber: window.windowNumber, context: nil, characters: "",
                                                charactersIgnoringModifiers: "", isARepeat: false, keyCode: 125)!)
        }
        XCTAssertEqual(session.moves.first?.offset.height ?? 0, -79, accuracy: 0.01)
        // A click without a drag on a picture selects it and moves nothing.
        let before = session.moves
        let now = CGPoint(x: image.rect.midX + 120, y: image.rect.midY - 79).applying(info.toUserSpace)
        view.mouseDown(with: event(.leftMouseDown, at: now))
        view.mouseUp(with: event(.leftMouseUp, at: now))
        XCTAssertEqual(session.moves, before)
        XCTAssertEqual(view.selectedItem, image)
    }

    /// In the app each action is its own event; here, group them by hand.
    private func grouped(_ session: EditSession, _ body: () -> Void) {
        session.undoManager.beginUndoGrouping()
        body()
        session.undoManager.endUndoGrouping()
    }

    private func rebuilt(_ session: EditSession, _ change: () -> Void) async throws {
        let done = expectation(description: "working copy rebuilt")
        session.onWorkingCopyChanged = { _, _ in done.fulfill() }
        change()
        await fulfillment(of: [done], timeout: 20)
        session.onWorkingCopyChanged = nil
    }
}
