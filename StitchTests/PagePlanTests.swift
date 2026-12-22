import AppKit
import PDFKit
import XCTest
@testable import Stitch

/// Reordering, rotating, deleting and duplicating pages: the `PagePlan` model and the MuPDF shim that applies it.
final class PagePlanTests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func ids(_ plan: PagePlan, sources: Set<Int>) -> Set<UUID> {
        Set(plan.slots.filter { sources.contains($0.source) }.map(\.id))
    }

    // MARK: model

    func testMoveKeepsRelativeOrder() {
        var plan = PagePlan.identity(pageCount: 5)
        plan.move(ids(plan, sources: [1, 3]), to: 0)
        XCTAssertEqual(plan.slots.map(\.source), [1, 3, 0, 2, 4])
    }

    func testMoveToEnd() {
        var plan = PagePlan.identity(pageCount: 5)
        plan.move(ids(plan, sources: [0]), to: 5)
        XCTAssertEqual(plan.slots.map(\.source), [1, 2, 3, 4, 0])
    }

    func testMoveIntoTheMiddleCountsPositionsBeforeTheMove() {
        var plan = PagePlan.identity(pageCount: 5)
        // Drop pages 0 and 1 before page 4 (index 4 in the plan as it was).
        plan.move(ids(plan, sources: [0, 1]), to: 4)
        XCTAssertEqual(plan.slots.map(\.source), [2, 3, 0, 1, 4])
    }

    func testRotateWraps() {
        var plan = PagePlan.identity(pageCount: 2)
        let first = ids(plan, sources: [0])
        plan.rotate(first, by: -90)
        XCTAssertEqual(plan.slots[0].turn, 270)
        XCTAssertEqual(plan.slots[1].turn, 0)
        for _ in 0..<4 { plan.rotate(first, by: 90) }
        XCTAssertEqual(plan.slots[0].turn, 270)
        plan.rotate(first, by: 90)
        XCTAssertEqual(plan.slots[0].turn, 0)
    }

    func testDeleteRefusesLastPages() {
        var plan = PagePlan.identity(pageCount: 3)
        let before = plan
        XCTAssertFalse(plan.delete(Set(plan.slots.map(\.id))))
        XCTAssertEqual(plan, before)
        XCTAssertTrue(plan.delete(ids(plan, sources: [1])))
        XCTAssertEqual(plan.slots.map(\.source), [0, 2])
    }

    func testDuplicatePlacesCopyAfterOriginal() {
        var plan = PagePlan.identity(pageCount: 3)
        plan.rotate(ids(plan, sources: [1]), by: 90)
        let original = plan.slots[1].id
        let copies = plan.duplicate([original])
        XCTAssertEqual(plan.slots.map(\.source), [0, 1, 1, 2])
        XCTAssertEqual(copies, [plan.slots[2].id])
        XCTAssertNotEqual(plan.slots[2].id, original)
        XCTAssertEqual(plan.slots[2].turn, 90)
        XCTAssertEqual(Set(plan.slots.map(\.id)).count, 4)
    }

    func testSubsetKeepsDisplayOrder() {
        var plan = PagePlan.identity(pageCount: 4)
        plan.move(ids(plan, sources: [3]), to: 0)          // [3, 0, 1, 2]
        let sub = plan.subset(ids(plan, sources: [1, 3]))
        XCTAssertEqual(sub.slots.map(\.source), [3, 1])
    }

    func testDisplayIndexesOfSource() {
        var plan = PagePlan.identity(pageCount: 3)
        plan.duplicate(ids(plan, sources: [0]))             // [0, 0, 1, 2]
        plan.move(ids(plan, sources: [2]), to: 1)           // [0, 2, 0, 1]
        XCTAssertEqual(plan.displayIndexes(ofSource: 0), [0, 2])
        XCTAssertEqual(plan.displayIndexes(ofSource: 2), [1])
        XCTAssertEqual(plan.index(of: plan.slots[3].id), 3)
        XCTAssertEqual(plan.slot(at: 1)?.source, 2)
        XCTAssertNil(plan.slot(at: 4))
    }

    func testIdentity() {
        var plan = PagePlan.identity(pageCount: 3)
        XCTAssertTrue(plan.isIdentity)
        plan.rotate([plan.slots[0].id], by: 90)
        XCTAssertFalse(plan.isIdentity)
    }

    // MARK: applying it with MuPDF

    func testApplyPlanReordersRotatesDuplicates() throws {
        let src = fx.textPDF("three.pdf", pages: 3, label: "Plan")
        let plan = PagePlan(slots: [PageSlot(id: UUID(), source: 2, turn: 0),
                                    PageSlot(id: UUID(), source: 0, turn: 90),
                                    PageSlot(id: UUID(), source: 0, turn: 0)])
        let doc = try MuPDFDocument(url: src)
        try doc.apply(plan)
        let out = fx.url("planned.pdf")
        try doc.save(to: out)

        let after = try MuPDFDocument(url: out)
        XCTAssertEqual(after.pageCount, 3)
        func text(_ page: Int) throws -> String { String(String.UnicodeScalarView(try after.chars(onPage: page).map(\.scalar))) }
        XCTAssertTrue(try text(0).contains("Plan page 3"))
        XCTAssertTrue(try text(1).contains("Plan page 1"))
        XCTAssertTrue(try text(2).contains("Plan page 1"))
        XCTAssertEqual(try after.pageInfo(1).rotation, 90)
        XCTAssertEqual(try after.pageInfo(2).rotation, 0)

        let pdf = try XCTUnwrap(PDFDocument(url: out))
        let one = try XCTUnwrap(pdf.page(at: 1)?.pageRef)
        let two = try XCTUnwrap(pdf.page(at: 2)?.pageRef)
        XCTAssertFalse(one === two)
        // A duplicate is its own page object, not the same object listed twice.
        XCTAssertTrue(one.dictionary != two.dictionary)
    }

    func testApplyKeepsOriginalRotation() throws {
        let src = fx.scannedPDF("sideways.pdf", words: "Turned", sideways: true)   // /Rotate 90
        let doc = try MuPDFDocument(url: src)
        try doc.apply(PagePlan(slots: [PageSlot(id: UUID(), source: 0, turn: 270)]))
        XCTAssertEqual(try doc.pageInfo(0).rotation, 0)
    }

    func testApplyDropsTrailingPages() throws {
        // [0, 1] of a 3-page file looks like an identity plan, but page 3 is gone.
        let src = fx.textPDF("three.pdf", pages: 3, label: "Trail")
        let doc = try MuPDFDocument(url: src)
        let full = PagePlan.identity(pageCount: 3)
        let firstTwo = full.subset(Set(full.slots.prefix(2).map(\.id)))
        XCTAssertTrue(firstTwo.isIdentity)
        try doc.apply(firstTwo)
        XCTAssertEqual(doc.pageCount, 2)
    }

    func testApplyRejectsPagesThatDontExist() throws {
        let doc = try MuPDFDocument(url: fx.textPDF("one.pdf", pages: 1, label: "Bad"))
        XCTAssertThrowsError(try doc.apply(PagePlan(slots: [PageSlot(id: UUID(), source: 4, turn: 0)])))
        XCTAssertEqual(doc.pageCount, 1)
    }

    /// The one-page form with a plain page after it. (PDFKit writes no /AcroForm: its widgets are found
    /// through the pages.)
    private func twoPageForm() throws -> URL {
        let form = try XCTUnwrap(PDFDocument(url: fx.formPDF("form.pdf")))
        let extra = try XCTUnwrap(PDFDocument(url: fx.textPDF("extra.pdf", pages: 1, label: "Extra"))?.page(at: 0))
        form.insert(extra, at: 1)
        let out = fx.url("form2.pdf")
        XCTAssertTrue(form.write(to: out))
        return out
    }

    func testApplyPlanKeepsFormFields() throws {
        let doc = try MuPDFDocument(url: try twoPageForm())
        let before = try doc.fields()
        XCTAssertEqual(before.count, 4)
        try doc.apply(PagePlan(slots: [PageSlot(id: UUID(), source: 1, turn: 0), PageSlot(id: UUID(), source: 0, turn: 0)]))
        let after = try doc.fields()
        XCTAssertEqual(after.map(\.name).sorted(), before.map(\.name).sorted())
        XCTAssertTrue(after.allSatisfy { $0.page == 1 })
        try doc.setField("First Name", to: "Ada")

        let out = fx.url("reversed.pdf")
        try doc.save(to: out)
        let reopened = try MuPDFDocument(url: out)
        XCTAssertEqual(try reopened.fields().first { $0.name == "First Name" }?.value, "Ada")
        let pdf = try XCTUnwrap(PDFDocument(url: out))
        let names = (pdf.page(at: 1)?.annotations ?? []).compactMap(\.fieldName)
        XCTAssertEqual(Set(names), ["First Name", "Email", "Student ID", "Agree"])
    }

    func testDuplicatedFormPageSharesItsFields() throws {
        let doc = try MuPDFDocument(url: fx.formPDF("form.pdf"))
        try doc.apply(PagePlan(slots: [PageSlot(id: UUID(), source: 0, turn: 0), PageSlot(id: UUID(), source: 0, turn: 0)]))
        let fields = try doc.fields()
        XCTAssertEqual(fields.filter { $0.name == "Email" }.map(\.page), [0, 1])
        XCTAssertEqual(fields.filter { $0.name == "Agree" }.map(\.page), [0, 1])
        try doc.setField("Email", to: "ada@example.com")
        XCTAssertEqual(try doc.fields().filter { $0.name == "Email" }.map(\.value), ["ada@example.com", "ada@example.com"])

        let out = fx.url("duplicated.pdf")
        try doc.save(to: out)
        let reopened = try MuPDFDocument(url: out)
        XCTAssertEqual(try reopened.fields().filter { $0.name == "Email" }.map(\.value), ["ada@example.com", "ada@example.com"])
        let pdf = try XCTUnwrap(PDFDocument(url: out))
        for page in 0..<2 {
            let names = (pdf.page(at: page)?.annotations ?? []).compactMap(\.fieldName)
            XCTAssertEqual(Set(names), ["First Name", "Email", "Student ID", "Agree"], "page \(page)")
        }
    }

    func testApplyPlanKeepsOutlineToKeptPages() throws {
        let linked = fx.linkedPDF("linked.pdf", pages: 3)
        let src = fx.url("outlined.pdf")
        try PDFTools.addOutline([OutlineEntry(title: "One", pageIndex: 0), OutlineEntry(title: "Two", pageIndex: 1),
                                 OutlineEntry(title: "Three", pageIndex: 2)], to: linked, writingTo: src)
        XCTAssertNotNil(PDFDocument(url: src)?.outlineRoot)

        let doc = try MuPDFDocument(url: src)
        try doc.apply(PagePlan(slots: [PageSlot(id: UUID(), source: 0, turn: 0), PageSlot(id: UUID(), source: 2, turn: 0)]))
        let out = fx.url("dropped.pdf")
        try doc.save(to: out)

        let pdf = try XCTUnwrap(PDFDocument(url: out))
        XCTAssertEqual(pdf.pageCount, 2)
        let root = try XCTUnwrap(pdf.outlineRoot)
        let entries = (0..<root.numberOfChildren).compactMap { root.child(at: $0) }
        XCTAssertEqual(entries.map(\.label), ["One", "Three"])
        XCTAssertEqual(entries.map { $0.destination?.page.map { pdf.index(for: $0) } }, [0, 1])
    }

    // MARK: the catalog

    /// A hand-built two-page PDF with the catalog entries PDFKit never writes: an /AcroForm (on page 1, "Name",
    /// a field that is its own widget, and "Code", a field with one widget kid that doesn't name its page),
    /// a structure tree, /PageLabels, /Lang, and an /OpenAction and old-style /Dests that point at page 1.
    /// `heavy` draws 300 KB of incompressible image on page 1. `orphan` adds a third field, "Orphan", whose
    /// widget is on no page (some form generators make these).
    private func catalogPDF(_ name: String, heavy: Bool = false, orphan: Bool = false) -> URL {
        func stream(_ dict: String, _ body: Data) -> Data {
            var d = Data("<< \(dict) /Length \(body.count) >>\nstream\n".utf8)
            d.append(body)
            d.append(Data("\nendstream".utf8))
            return d
        }
        let text = { (n: Int) in Data("/P <</MCID 0>> BDC BT /F1 24 Tf 72 700 Td (Catalog page \(n)) Tj ET EMC".utf8) }
        var page1 = text(1)
        var pixels = Data(count: 0)
        if heavy {
            page1.append(Data("\nq 400 0 0 250 72 100 cm /Im1 Do Q".utf8))
            var seed: UInt32 = 2463534242
            pixels = Data((0..<(400 * 250 * 3)).map { _ -> UInt8 in
                seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
                return UInt8(truncatingIfNeeded: seed)
            })
        }
        let objects: [Data] = [
            Data("""
            << /Type /Catalog /Pages 2 0 R /AcroForm 5 0 R /StructTreeRoot 12 0 R /MarkInfo << /Marked true >> \
            /PageLabels << /Nums [0 << /S /r >>] >> /Lang (en-GB) /OpenAction [3 0 R /Fit] \
            /Dests << /first [3 0 R /Fit] /second [4 0 R /Fit] >> >>
            """.utf8),
            Data("<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>".utf8),
            Data("""
            << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 6 0 R \
            /Resources << /Font << /F1 7 0 R >> /XObject << /Im1 15 0 R >> >> /Annots [8 0 R 10 0 R] /StructParents 0 >>
            """.utf8),
            Data("""
            << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 11 0 R \
            /Resources << /Font << /F1 7 0 R >> >> /StructParents 1 >>
            """.utf8),
            Data("<< /Fields [8 0 R 9 0 R\(orphan ? " 17 0 R" : "")] /DA (/Helv 12 Tf 0 g) /DR << /Font << /Helv 7 0 R >> >> >>".utf8),
            stream("", page1),
            Data("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>".utf8),
            Data("""
            << /Type /Annot /Subtype /Widget /FT /Tx /T (Name) /Rect [72 600 312 622] /P 3 0 R /F 4 \
            /DA (/Helv 12 Tf 0 g) >>
            """.utf8),
            Data("<< /FT /Tx /T (Code) /Kids [10 0 R] /DA (/Helv 12 Tf 0 g) >>".utf8),
            Data("<< /Type /Annot /Subtype /Widget /Parent 9 0 R /Rect [72 560 312 582] /F 4 >>".utf8),   // no /P: it's optional
            stream("", text(2)),
            Data("""
            << /Type /StructTreeRoot /K 13 0 R /ParentTree << /Nums [0 [14 0 R] 1 [16 0 R]] >> /ParentTreeNextKey 2 >>
            """.utf8),
            Data("<< /Type /StructElem /S /Document /P 12 0 R /K [14 0 R 16 0 R] >>".utf8),
            Data("<< /Type /StructElem /S /P /P 13 0 R /Pg 3 0 R /K 0 >>".utf8),
            stream("/Type /XObject /Subtype /Image /Width \(heavy ? 400 : 1) /Height \(heavy ? 250 : 1) /ColorSpace /DeviceRGB /BitsPerComponent 8",
                   heavy ? pixels : Data([0, 0, 0])),
            Data("<< /Type /StructElem /S /P /P 13 0 R /Pg 4 0 R /K 0 >>".utf8),
        ] + (orphan ? [Data("<< /Type /Annot /Subtype /Widget /FT /Tx /T (Orphan) /V (kept) /Rect [0 0 0 0] /F 2 >>".utf8)] : [])
        var file = Data("%PDF-1.7\n".utf8)
        var offsets: [Int] = []
        for (i, body) in objects.enumerated() {
            offsets.append(file.count)
            file.append(Data("\(i + 1) 0 obj\n".utf8))
            file.append(body)
            file.append(Data("\nendobj\n".utf8))
        }
        let xref = file.count
        file.append(Data("xref\n0 \(objects.count + 1)\n0000000000 65535 f \n".utf8))
        for offset in offsets { file.append(Data(String(format: "%010d 00000 n \n", offset).utf8)) }
        file.append(Data("trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n".utf8))
        let url = fx.url(name)
        XCTAssertNoThrow(try file.write(to: url))
        return url
    }

    /// The saved file's catalog, as CoreGraphics reads it.
    private func withCatalog(_ url: URL, _ body: (CGPDFDictionaryRef) throws -> Void) throws {
        let doc = try XCTUnwrap(CGPDFDocument(url as CFURL))
        try body(try XCTUnwrap(doc.catalog))
    }

    private func array(_ dict: CGPDFDictionaryRef, _ key: String) -> CGPDFArrayRef? {
        var value: CGPDFArrayRef?
        return CGPDFDictionaryGetArray(dict, key, &value) ? value : nil
    }

    private func dictionary(_ dict: CGPDFDictionaryRef, _ key: String) -> CGPDFDictionaryRef? {
        var value: CGPDFDictionaryRef?
        return CGPDFDictionaryGetDictionary(dict, key, &value) ? value : nil
    }

    private func fileSize(_ url: URL) throws -> Int {
        try XCTUnwrap(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
    }

    func testApplyPlanKeepsTheCatalog() throws {
        let src = catalogPDF("catalog.pdf")
        let doc = try MuPDFDocument(url: src)
        XCTAssertEqual(try doc.fields().map(\.name), ["Name", "Code"])
        try doc.apply(PagePlan(slots: [PageSlot(id: UUID(), source: 1, turn: 0), PageSlot(id: UUID(), source: 0, turn: 0)]))
        XCTAssertEqual(try doc.fields().map(\.page), [1, 1])
        try doc.setField("Name", to: "Ada")
        try doc.setField("Code", to: "42")
        let out = fx.url("catalog-reversed.pdf")
        try doc.save(to: out)

        XCTAssertEqual(try MuPDFDocument(url: out).fields().map(\.value), ["Ada", "42"])
        try withCatalog(out) { catalog in
            let form = try XCTUnwrap(dictionary(catalog, "AcroForm"), "the catalog keeps /AcroForm")
            let fields = try XCTUnwrap(array(form, "Fields"))
            XCTAssertEqual(CGPDFArrayGetCount(fields), 2)
            var code: CGPDFDictionaryRef?
            XCTAssertTrue(CGPDFArrayGetDictionary(fields, 1, &code))
            XCTAssertEqual(code.flatMap { array($0, "Kids") }.map(CGPDFArrayGetCount), 1, "Code keeps its widget")
            XCTAssertNil(dictionary(catalog, "PageLabels"), "labels go by index, so they'd name the wrong pages")
            XCTAssertNotNil(dictionary(catalog, "StructTreeRoot"))
            var lang: CGPDFStringRef?
            XCTAssertTrue(CGPDFDictionaryGetString(catalog, "Lang", &lang))
            XCTAssertNotNil(array(catalog, "OpenAction"), "it points at a page that's still there")
            XCTAssertEqual(dictionary(catalog, "Dests").map(CGPDFDictionaryGetCount), 2)
        }
    }

    func testDuplicateMakesCopiesWidgetsOfTheSameFields() throws {
        let doc = try MuPDFDocument(url: catalogPDF("catalog.pdf"))
        try doc.apply(PagePlan(slots: [PageSlot(id: UUID(), source: 0, turn: 0), PageSlot(id: UUID(), source: 0, turn: 0),
                                       PageSlot(id: UUID(), source: 1, turn: 0)]))
        let fields = try doc.fields()
        XCTAssertEqual(fields.filter { $0.name == "Name" }.map(\.page), [0, 1])
        XCTAssertEqual(fields.filter { $0.name == "Code" }.map(\.page), [0, 1])
        try doc.setField("Name", to: "Ada")
        try doc.setField("Code", to: "42")
        let out = fx.url("catalog-duplicated.pdf")
        try doc.save(to: out)

        let reopened = try MuPDFDocument(url: out)
        XCTAssertEqual(try reopened.fields().map(\.value), ["Ada", "42", "Ada", "42"])
        try withCatalog(out) { catalog in
            // Still two fields, each now with a widget on both pages ("Name" was split into a field and a widget).
            let fields = try XCTUnwrap(dictionary(catalog, "AcroForm").flatMap { array($0, "Fields") })
            XCTAssertEqual(CGPDFArrayGetCount(fields), 2)
            for i in 0..<2 {
                var field: CGPDFDictionaryRef?
                XCTAssertTrue(CGPDFArrayGetDictionary(fields, i, &field))
                XCTAssertEqual(field.flatMap { array($0, "Kids") }.map(CGPDFArrayGetCount), 2, "field \(i)")
            }
        }
    }

    func testDroppedPageIsGoneFromTheFile() throws {
        // Page 1's form widgets, structure element, open action and named destination all point at it; once
        // it's dropped, none of them may keep its 300 KB image in the file.
        let src = catalogPDF("heavy.pdf", heavy: true)
        XCTAssertGreaterThan(try fileSize(src), 300_000)
        let doc = try MuPDFDocument(url: src)
        try doc.apply(PagePlan(slots: [PageSlot(id: UUID(), source: 1, turn: 0)]))
        XCTAssertEqual(try doc.fields(), [])
        let out = fx.url("light.pdf")
        try doc.save(to: out)

        XCTAssertLessThan(try fileSize(out), 20_000)
        XCTAssertEqual(try MuPDFDocument(url: out).pageCount, 1)
        try withCatalog(out) { catalog in
            XCTAssertEqual(dictionary(catalog, "AcroForm").flatMap { array($0, "Fields") }.map(CGPDFArrayGetCount), 0)
            XCTAssertNil(array(catalog, "OpenAction"))
            XCTAssertEqual(dictionary(catalog, "Dests").map(CGPDFDictionaryGetCount), 1)
            XCTAssertNil(dictionary(catalog, "PageLabels"))
        }
    }

    func testTurningPagesKeepsPageLabels() throws {
        let doc = try MuPDFDocument(url: catalogPDF("catalog.pdf"))
        try doc.apply(PagePlan(slots: [PageSlot(id: UUID(), source: 0, turn: 90), PageSlot(id: UUID(), source: 1, turn: 0)]))
        let out = fx.url("catalog-turned.pdf")
        try doc.save(to: out)
        try withCatalog(out) { catalog in
            XCTAssertNotNil(dictionary(catalog, "PageLabels"))
        }
    }

    /// The names of the fields the saved file's /AcroForm lists at its top level.
    private func topLevelFieldNames(_ url: URL) throws -> [String] {
        var names: [String] = []
        try withCatalog(url) { catalog in
            let fields = try XCTUnwrap(dictionary(catalog, "AcroForm").flatMap { array($0, "Fields") })
            for i in 0..<CGPDFArrayGetCount(fields) {
                var field: CGPDFDictionaryRef?
                var title: CGPDFStringRef?
                guard CGPDFArrayGetDictionary(fields, i, &field), let field, CGPDFDictionaryGetString(field, "T", &title),
                      let title, let name = CGPDFStringCopyTextString(title) else { continue }
                names.append(name as String)
            }
        }
        return names
    }

    func testFieldsOnNoPageSurvive() throws {
        // Reordering keeps every field, including one whose widget was never on a page.
        let doc = try MuPDFDocument(url: catalogPDF("orphan.pdf", orphan: true))
        try doc.apply(PagePlan(slots: [PageSlot(id: UUID(), source: 1, turn: 0), PageSlot(id: UUID(), source: 0, turn: 0)]))
        let out = fx.url("orphan-reversed.pdf")
        try doc.save(to: out)
        XCTAssertEqual(try topLevelFieldNames(out), ["Name", "Code", "Orphan"])

        // Dropping page 1 removes only its widgets' fields.
        let dropping = try MuPDFDocument(url: catalogPDF("orphan2.pdf", orphan: true))
        try dropping.apply(PagePlan(slots: [PageSlot(id: UUID(), source: 1, turn: 0)]))
        let dropped = fx.url("orphan-dropped.pdf")
        try dropping.save(to: dropped)
        XCTAssertEqual(try topLevelFieldNames(dropped), ["Orphan"])
    }
}

/// Page actions on an open document: `EditSession` owns the plan, keeps overlays and History on their pages,
/// undoes each action as one step, and maps the viewer's (display) pages to the original's (source) pages.
@MainActor
final class PageActionTests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func session(_ label: String = "Doc") throws -> EditSession {
        let session = try EditSession(original: fx.textPDF("\(label).pdf", pages: 3, label: label), password: nil)
        // In the app each action is its own event; here, group them by hand.
        session.undoManager.groupsByEvent = false
        return session
    }

    private func step(_ session: EditSession, _ body: () -> Void) {
        session.undoManager.beginUndoGrouping()
        body()
        session.undoManager.endUndoGrouping()
    }

    private func id(_ session: EditSession, at display: Int) -> UUID { session.plan.slots[display].id }

    private func note(page: Int, _ text: String = "Note") -> Overlay {
        Overlay(page: page, rect: CGRect(x: 100, y: 300, width: 120, height: 24), rotation: 0, kind: .text(TextBox(text: text)))
    }

    /// Waits for the next working copy. `whole` is true when the viewer was told to swap the whole document.
    private func rebuilt(_ session: EditSession, _ change: () -> Void) async throws -> (whole: Bool, pages: Set<Int>) {
        let done = expectation(description: "working copy rebuilt")
        var result = (whole: false, pages: Set<Int>())
        session.onPagesChanged = { _ in result = (true, []); done.fulfill() }
        session.onWorkingCopyChanged = { _, pages in result = (false, pages); done.fulfill() }
        change()
        await fulfillment(of: [done], timeout: 20)
        session.onPagesChanged = nil
        session.onWorkingCopyChanged = nil
        return result
    }

    private func text(_ url: URL, page: Int) throws -> String {
        String(String.UnicodeScalarView(try MuPDFDocument(url: url).chars(onPage: page).map(\.scalar)))
    }

    func testOverlayFollowsItsPage() throws {
        let s = try session()
        defer { s.close() }
        step(s) { s.add(note(page: 0), actionName: "Text Box") }
        step(s) { s.movePages([id(s, at: 0)], to: 3) }
        XCTAssertEqual(s.plan.slots.map(\.source), [1, 2, 0])
        XCTAssertEqual(s.overlays[0].page, 2)
    }

    func testDeleteRemovesOverlayAndUndoRestoresIt() throws {
        let s = try session()
        defer { s.close() }
        let ov = note(page: 1)
        step(s) { s.add(ov, actionName: "Text Box") }
        var removed: [Overlay] = []
        step(s) { removed = s.deletePages([id(s, at: 1)]) }
        XCTAssertEqual(removed.map(\.id), [ov.id])
        XCTAssertTrue(s.overlays.isEmpty)
        XCTAssertEqual(s.pageCount, 2)
        XCTAssertEqual(s.sourcePageCount, 3)
        XCTAssertNil(s.history.entries[0].page, "the deleted page's History entry shows no page")
        XCTAssertEqual(s.history.entries.last?.summary, "Deleted page 2")
        XCTAssertEqual(s.undoManager.undoActionName, "Delete Pages")

        s.undoManager.undo()
        XCTAssertEqual(s.overlays.map(\.id), [ov.id])
        XCTAssertEqual(s.overlays.first?.page, 1)
        XCTAssertEqual(s.pageCount, 3)
        XCTAssertEqual(s.history.entries[0].page, 1)
        XCTAssertEqual(s.history.cursor, 1)

        s.undoManager.redo()
        XCTAssertTrue(s.overlays.isEmpty)
        XCTAssertEqual(s.pageCount, 2)
        XCTAssertNil(s.history.entries[0].page)
        XCTAssertEqual(s.history.cursor, 2)
    }

    func testDeleteRefusesEveryPage() throws {
        let s = try session()
        defer { s.close() }
        let all = Set(s.plan.slots.map(\.id))
        XCTAssertTrue(s.deletePages(all).isEmpty)
        XCTAssertEqual(s.pageCount, 3)
        XCTAssertTrue(s.plan.isIdentity)
        XCTAssertTrue(s.history.entries.isEmpty)
        XCTAssertFalse(s.undoManager.canUndo)
        XCTAssertFalse(s.hasUnsavedChanges(currentForm: [:]))
    }

    func testPageActionIsOneHistoryEntry() throws {
        let s = try session()
        defer { s.close() }
        step(s) { s.rotatePages([id(s, at: 0), id(s, at: 2)], by: 90) }
        XCTAssertEqual(s.history.entries.count, 1)
        XCTAssertEqual(s.history.entries.last?.summary, "Rotated 2 pages right")
        XCTAssertEqual(s.history.entries.last?.kind, .pages)
        XCTAssertEqual(s.plan.slots.map(\.turn), [90, 0, 90])
        XCTAssertTrue(s.hasUnsavedChanges(currentForm: [:]))
        XCTAssertEqual(s.undoManager.undoActionName, "Rotate")
        s.undoManager.undo()
        XCTAssertTrue(s.plan.isIdentity)
    }

    func testSummaries() throws {
        let s = try session()
        defer { s.close() }
        step(s) { s.movePages([id(s, at: 2)], to: 0) }
        XCTAssertEqual(s.history.entries.last?.summary, "Moved page 3 to 1")
        step(s) { s.movePages([id(s, at: 0), id(s, at: 1)], to: 3) }
        XCTAssertEqual(s.history.entries.last?.summary, "Moved 2 pages")
        step(s) { s.rotatePages([id(s, at: 1)], by: -90) }
        XCTAssertEqual(s.history.entries.last?.summary, "Rotated page 2 left")
        var copies: [UUID] = []
        step(s) { copies = s.duplicatePages([id(s, at: 0)]) }
        XCTAssertEqual(s.history.entries.last?.summary, "Duplicated page 1")
        XCTAssertEqual(copies, [id(s, at: 1)])
        XCTAssertEqual(s.undoManager.undoActionName, "Duplicate Pages")
        step(s) { s.duplicatePages([id(s, at: 0), id(s, at: 3)]) }
        XCTAssertEqual(s.history.entries.last?.summary, "Duplicated 2 pages")
        step(s) { s.deletePages([id(s, at: 0), id(s, at: 1)]) }
        XCTAssertEqual(s.history.entries.last?.summary, "Deleted 2 pages")
        XCTAssertEqual(s.undoManager.undoActionName, "Delete Pages")
        step(s) { s.movePages([id(s, at: 0)], to: 0) }
        XCTAssertEqual(s.history.entries.count, 6, "a move that changes nothing isn't recorded")
    }

    func testBlocksUseDisplayPages() throws {
        let s = try session("Shown")
        defer { s.close() }
        step(s) { s.movePages([id(s, at: 2)], to: 0) }
        XCTAssertEqual(s.plan.slots.map(\.source), [2, 0, 1])
        let block = try XCTUnwrap(s.blocks(onPage: 0).first)
        XCTAssertTrue(block.text.contains("Shown page 3"))
        XCTAssertEqual(block.page, 0)
        XCTAssertEqual(s.items(onPage: 0).first?.page, 0)
        XCTAssertTrue(s.items(onPage: 0).first?.text.contains("Shown page 3") ?? false)
        let target = try XCTUnwrap(s.editTarget(at: CGPoint(x: block.rect.midX, y: block.rect.midY), page: 0))
        XCTAssertEqual(target.block.page, 0)
        XCTAssertTrue(target.block.text.contains("Shown page 3"))
    }

    func testTextEditOnDuplicateAppearsOnEveryCopy() async throws {
        let s = try session("Copy")
        defer { s.close() }
        let first = try await rebuilt(s) { step(s) { s.duplicatePages([id(s, at: 0)]) } }
        XCTAssertTrue(first.whole, "a page action swaps the whole document")
        let block = try XCTUnwrap(s.blocks(onPage: 1).first { $0.text.contains("Copy page 1") })
        let second = try await rebuilt(s) { step(s) { s.commitText("Copy page 9", for: block, editing: nil) } }
        XCTAssertFalse(second.whole)
        XCTAssertEqual(second.pages, [0, 1], "every display page that shows the edited page")
        XCTAssertEqual(s.textEdits.first?.page, 0, "stored by source page")
        XCTAssertEqual(PDFDocument(url: s.workingCopy)?.pageCount, 4)
        XCTAssertTrue(try text(s.workingCopy, page: 0).contains("Copy page 9"))
        XCTAssertTrue(try text(s.workingCopy, page: 1).contains("Copy page 9"))
        XCTAssertTrue(try text(s.workingCopy, page: 2).contains("Copy page 2"))
    }

    func testReplacingOnBothCopiesOfADuplicateMakesOneEdit() async throws {
        let s = try session("Twin")
        defer { s.close() }
        _ = try await rebuilt(s) { step(s) { s.duplicatePages([id(s, at: 0)]) } }
        let copies = try [0, 1].map { page in try XCTUnwrap(s.blocks(onPage: page).first { $0.text.contains("Twin page 1") }) }
        _ = try await rebuilt(s) {
            step(s) {
                s.commitTexts(copies.map { (text: "Twin page 8", block: $0, existing: nil) }, actionName: "Replace All",
                              summary: "Replaced 2")
            }
        }
        XCTAssertEqual(s.textEdits.count, 1, "one edit for one block of the original")
        // Typing the original text back through either copy takes the change back everywhere.
        let target = try XCTUnwrap(s.editTarget(at: CGPoint(x: copies[1].rect.midX, y: copies[1].rect.midY), page: 1))
        _ = try await rebuilt(s) { step(s) { s.commitText(copies[1].text, for: target.block, editing: target.edit) } }
        XCTAssertTrue(s.textEdits.isEmpty)
        XCTAssertTrue(try text(s.workingCopy, page: 0).contains("Twin page 1"))
        XCTAssertTrue(try text(s.workingCopy, page: 1).contains("Twin page 1"))
        // A new edit through one copy, then an edit through the other without `existing`, still makes one edit.
        _ = try await rebuilt(s) { step(s) { s.commitText("Twin page 5", for: copies[0], editing: nil) } }
        _ = try await rebuilt(s) { step(s) { s.commitText("Twin page 6", for: copies[1], editing: nil) } }
        XCTAssertEqual(s.textEdits.map(\.text), ["Twin page 6"])
    }

    func testPageActionRacingATextEditStillSwapsTheWholeDocument() async throws {
        let s = try session("Race")
        defer { s.close() }
        let block = try XCTUnwrap(s.blocks(onPage: 0).first)
        let result = try await rebuilt(s) {
            step(s) { s.movePages([id(s, at: 0)], to: 3) }
            step(s) { s.commitText("Race page 7", for: s.blocks(onPage: 1).first ?? block, editing: nil) }
        }
        XCTAssertTrue(result.whole, "the text edit's rebuild replaced the page action's, and still swaps the whole document")
        XCTAssertTrue(try text(s.workingCopy, page: 0).contains("Race page 2"))
        XCTAssertTrue(try text(s.workingCopy, page: 1).contains("Race page 7"))
        XCTAssertTrue(try text(s.workingCopy, page: 2).contains("Race page 1"))
    }

    func testTextEditOnTurnedPageLandsInPlace() async throws {
        let s = try session("Spin")
        defer { s.close() }
        _ = try await rebuilt(s) { step(s) { s.rotatePages([id(s, at: 0)], by: 90) } }
        let block = try XCTUnwrap(s.blocks(onPage: 0).first { $0.text.contains("Spin page 1") })
        let info = try XCTUnwrap(s.pageInfo(0))
        _ = try await rebuilt(s) { step(s) { s.commitText("Spin page 7", for: block, editing: nil) } }
        let out = try SaveCopy.run(s.saveRequest(fallbackFolder: fx.dir))
        let saved = try MuPDFDocument(url: out.url)
        let savedInfo = try saved.pageInfo(0)
        XCTAssertEqual(savedInfo.rotation, 90)
        let edited = try XCTUnwrap(TextLayout.blocks(from: try saved.chars(onPage: 0), page: 0).first { $0.text.contains("Spin page 7") })
        let was = block.rect.applying(info.toUserSpace)
        let now = edited.rect.applying(savedInfo.toUserSpace)
        XCTAssertEqual(now.midX, was.midX, accuracy: 2)
        XCTAssertEqual(now.midY, was.midY, accuracy: 2)
    }

    func testHistoryPagesFollowMoves() throws {
        let s = try session()
        defer { s.close() }
        step(s) { s.add(note(page: 2), actionName: "Text Box") }
        XCTAssertEqual(s.history.entries[0].page, 2)
        step(s) { s.movePages([id(s, at: 2)], to: 0) }
        XCTAssertEqual(s.history.entries[0].page, 0)
        XCTAssertEqual(s.overlays[0].page, 0)
        s.undoManager.undo()
        XCTAssertEqual(s.history.entries[0].page, 2)
        XCTAssertEqual(s.overlays[0].page, 2)
    }

    func testSaveRequestCarriesThePlan() throws {
        let s = try session()
        defer { s.close() }
        step(s) { s.movePages([id(s, at: 2)], to: 0) }
        let request = s.saveRequest(fallbackFolder: fx.dir)
        XCTAssertEqual(request.plan, s.plan)
        let out = try SaveCopy.run(request)
        XCTAssertTrue(try text(out.url, page: 0).contains("Doc page 3"))
    }

    // MARK: in a document window

    /// Keeps the windows' `DocumentController` alive (the controllers hold it weakly).
    private var documents: DocumentController?

    /// A document window on `url`, not shown, with its own preferences; each `step` is one undo step.
    private func window(_ url: URL) throws -> DocumentWindowController {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchPageActionTests")!)
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        let session = try EditSession(original: url, password: nil)
        session.undoManager.groupsByEvent = false
        return DocumentWindowController(session: session, prefs: prefs, documents: documents)
    }

    /// Runs `change` and waits until the window has swapped in the rearranged pages.
    private func swapped(_ c: DocumentWindowController, _ change: () -> Void) async {
        let done = expectation(description: "pages swapped in")
        let swap = c.session.onPagesChanged
        c.session.onPagesChanged = { swap?($0); done.fulfill() }
        change()
        await fulfillment(of: [done], timeout: 20)
        c.session.onPagesChanged = swap
    }

    /// The viewer page an overlay is drawn on.
    private func drawnPage(_ c: DocumentWindowController, _ id: UUID) -> Int? {
        guard let doc = c.pdfView.document else { return nil }
        return (0..<doc.pageCount).first { i in
            doc.page(at: i)?.annotations.contains { ($0 as? OverlayAnnotation)?.overlay.id == id } == true
        }
    }

    func testTypedFormValueSurvivesDeleteAndUndo() async throws {
        let c = try window(fx.formPDF("Form.pdf", pages: 2))
        defer { c.close() }
        let field = try XCTUnwrap(c.pdfView.document?.page(at: 0)?.annotations.first { $0.fieldName == "First Name" })
        field.widgetStringValue = "Ada"
        await swapped(c) { step(c.session) { c.deletePages([id(c.session, at: 0)]) } }
        XCTAssertEqual(c.pdfView.document?.pageCount, 1)
        XCTAssertNil(c.currentForm()["First Name"], "its page is gone")
        XCTAssertTrue(c.needsSaving)
        XCTAssertEqual(c.session.formValues["First Name"], "Ada", "still remembered, though its page is deleted")
        await swapped(c) { c.session.undoManager.undo() }
        XCTAssertEqual(c.pdfView.document?.pageCount, 2)
        XCTAssertEqual(c.currentForm()["First Name"], "Ada")
    }

    func testOverlaysWaitForTheRearrangedPages() async throws {
        let c = try window(fx.textPDF("Wait.pdf", pages: 3, label: "Wait"))
        defer { c.close() }
        let ov = note(page: 0)
        step(c.session) { c.session.add(ov, actionName: "Text Box") }
        XCTAssertEqual(drawnPage(c, ov.id), 0)
        var drawnBefore: Int?
        await swapped(c) {
            step(c.session) { c.movePages([id(c.session, at: 0)], to: 3) }
            drawnBefore = drawnPage(c, ov.id)
        }
        XCTAssertEqual(drawnBefore, 0, "drawn where it is until the rearranged pages arrive")
        XCTAssertEqual(drawnPage(c, ov.id), 2)
        XCTAssertTrue(c.pdfView.document?.page(at: 2)?.string?.contains("Wait page 1") == true)
        XCTAssertEqual(c.ui.shownPlan, c.session.plan)
    }

    func testViewerStaysOnTheSamePage() async throws {
        let c = try window(fx.textPDF("Stay.pdf", pages: 4, label: "Stay"))
        defer { c.close() }
        c.goToPage(2)
        XCTAssertEqual(c.pdfView.currentPageIndex, 2)
        await swapped(c) { step(c.session) { c.movePages([id(c.session, at: 2)], to: 0) } }
        XCTAssertEqual(c.pdfView.currentPageIndex, 0, "follows its page to the front")
        await swapped(c) { step(c.session) { c.deletePages([id(c.session, at: 0)]) } }
        XCTAssertEqual(c.pdfView.currentPageIndex, 0, "its page is gone: the one after it")
        XCTAssertTrue(c.pdfView.currentPage?.string?.contains("Stay page 1") == true)
    }

    func testFailedRebuildUndoesThePageAction() async throws {
        let url = fx.textPDF("Gone.pdf", pages: 3, label: "Gone")
        let c = try window(url)
        defer { c.close() }
        let ov = note(page: 1)
        step(c.session) { c.session.add(ov, actionName: "Text Box") }
        try breakRebuilds(c, url)
        let failed = expectation(description: "rebuild failed")
        let report = c.session.onError
        var toast: String?
        c.session.onError = { message in
            c.session.onError = report
            report?(message)
            toast = c.ui.toast?.text
            failed.fulfill()
        }
        step(c.session) { c.deletePages([id(c.session, at: 1)]) }
        await fulfillment(of: [failed], timeout: 20)
        XCTAssertEqual(c.session.pageCount, 3, "the delete was undone")
        XCTAssertEqual(c.session.overlays.map(\.page), [1])
        XCTAssertEqual(drawnPage(c, ov.id), 1)
        XCTAssertTrue(toast?.hasPrefix("Couldn't rearrange the pages") == true, toast ?? "no toast")
    }

    /// Makes every later rebuild fail: the original and the byte copy of it taken at open (`working-0.pdf`, what
    /// rebuilds read once M2 is fixed) are both gone. Deleting the original alone no longer breaks a rebuild.
    private func breakRebuilds(_ c: DocumentWindowController, _ url: URL) throws {
        try FileManager.default.removeItem(at: url)
        try FileManager.default.removeItem(at: c.session.workDir.appendingPathComponent("working-0.pdf"))
    }

    /// Waits for the next failed rebuild, after the window has handled it; returns the toast it showed.
    private func failed(_ c: DocumentWindowController, _ change: () -> Void) async -> String? {
        let done = expectation(description: "rebuild failed")
        let report = c.session.onError
        var toast: String?
        c.session.onError = { message in
            c.session.onError = report
            report?(message)
            toast = c.ui.toast?.text
            done.fulfill()
        }
        change()
        await fulfillment(of: [done], timeout: 20)
        return toast
    }

    func testEditsWaitForTheRearrangedPages() async throws {
        let c = try window(fx.textPDF("Hold.pdf", pages: 3, label: "Hold"))
        defer { c.close() }
        let spot = CGPoint(x: 200, y: 400)
        var held = false, placed: [Overlay] = [], toast: String?
        await swapped(c) {
            step(c.session) { c.movePages([id(c.session, at: 0)], to: 3) }
            held = c.pdfView.editsHeld()
            step(c.session) {
                c.placeTextBox(page: 0, at: spot, text: "Hi")
                c.insertText("Hi", actionName: "Text")
                c.place(.date, page: 0, at: spot)
            }
            placed = c.session.overlays
            toast = c.ui.toast?.text
        }
        XCTAssertTrue(held)
        XCTAssertTrue(placed.isEmpty, "nothing lands on a page by the old page numbers")
        XCTAssertEqual(toast, "One moment: the pages are still being rearranged")
        XCTAssertFalse(c.pdfView.editsHeld())
        c.placeTextBox(page: 0, at: spot, text: "Hi", select: false)
        XCTAssertEqual(c.session.overlays.map(\.page), [0])
    }

    func testFailureAfterTwoPageActionsGoesBackToTheShownPages() async throws {
        let url = fx.textPDF("Two.pdf", pages: 3, label: "Two")
        let c = try window(url)
        defer { c.close() }
        try breakRebuilds(c, url)
        let toast = await failed(c) {
            step(c.session) { c.movePages([id(c.session, at: 0)], to: 3) }
            step(c.session) { c.rotatePages([id(c.session, at: 0)], by: 90) }
            c.session.undoManager.undo()
        }
        XCTAssertEqual(c.session.plan, c.ui.shownPlan, "the move is undone too")
        XCTAssertFalse(c.pdfView.editsHeld())
        XCTAssertTrue(toast?.hasPrefix("Couldn't rearrange the pages, so it was undone") == true, toast ?? "no toast")
    }

    func testFailureAfterUndoRedoesThePageAction() async throws {
        let url = fx.textPDF("Back.pdf", pages: 3, label: "Back")
        let c = try window(url)
        defer { c.close() }
        await swapped(c) { step(c.session) { c.deletePages([id(c.session, at: 0)]) } }
        try breakRebuilds(c, url)
        let toast = await failed(c) { c.session.undoManager.undo() }
        XCTAssertEqual(c.session.pageCount, 2, "back to the pages shown")
        XCTAssertEqual(c.session.plan, c.ui.shownPlan)
        XCTAssertTrue(toast?.hasPrefix("Couldn't undo that, so it was redone") == true, toast ?? "no toast")
    }

    func testTypingBeforeAPageActionIsItsOwnUndoStep() async throws {
        let c = try window(fx.textPDF("Type.pdf", pages: 3, label: "Type"))
        defer { c.close() }
        // As in the app: UndoManager groups each event's changes into one step.
        c.session.undoManager.groupsByEvent = true
        c.placeTextBox(page: 1, at: CGPoint(x: 200, y: 400), text: "Hi")
        XCTAssertTrue(c.pdfView.isEditingText)
        await swapped(c) { c.deletePages([id(c.session, at: 0)]) }
        XCTAssertEqual(c.session.overlays.map(\.page), [0], "committed before the delete, then moved up with its page")
        let entries = c.session.history.entries
        XCTAssertEqual(entries.map(\.kind), [.text, .pages])
        XCTAssertNotEqual(entries[0].group, entries[1].group)
        await swapped(c) { c.session.undoManager.undo() }
        XCTAssertEqual(c.session.pageCount, 3)
        XCTAssertEqual(c.session.overlays.map(\.page), [1], "Undo takes back the delete, not the typing")
    }

    func testChangeCountFollowsMovedAndDuplicatedPages() throws {
        let s = try session("Count")
        defer { s.close() }
        let block = try XCTUnwrap(s.blocks(onPage: 0).first { $0.text.contains("Count page 1") })
        step(s) { s.commitText("Count page 9", for: block, editing: nil) }
        let item = try XCTUnwrap(s.items(onPage: 1).first)
        step(s) { s.move(item, by: CGSize(width: 10, height: 0)) }
        step(s) { s.add(note(page: 2), actionName: "Text Box") }
        XCTAssertEqual((0..<3).map(s.changeCount(onDisplayPage:)), [1, 1, 1])
        step(s) { s.movePages([id(s, at: 0)], to: 3) }
        XCTAssertEqual(s.plan.slots.map(\.source), [1, 2, 0])
        XCTAssertEqual((0..<3).map(s.changeCount(onDisplayPage:)), [1, 1, 1], "each count follows its page")
        step(s) { s.duplicatePages([id(s, at: 1)]) }
        step(s) { s.duplicatePages([id(s, at: 3)]) }
        XCTAssertEqual(s.plan.slots.map(\.source), [1, 2, 2, 0, 0])
        XCTAssertEqual((0..<5).map(s.changeCount(onDisplayPage:)), [1, 1, 0, 1, 1],
                       "a text edit shows on every copy; a text box stays on its own page")
        XCTAssertEqual(s.changeCount(onDisplayPage: 9), 0)
    }

    func testMovingPagesWaitsForTheRearrangedPages() async throws {
        let c = try window(fx.textPDF("Order.pdf", pages: 3, label: "Order"))
        defer { c.close() }
        var during: [Int] = [], toast: String?
        await swapped(c) {
            step(c.session) { c.rotatePages([id(c.session, at: 0)], by: 90) }
            step(c.session) { c.movePages([id(c.session, at: 2)], to: 0) }
            during = c.session.plan.slots.map(\.source)
            toast = c.ui.toast?.text
        }
        XCTAssertEqual(during, [0, 1, 2], "a drop position means the pages shown, which aren't the session's yet")
        XCTAssertEqual(toast, "One moment: the pages are still being rearranged")
        step(c.session) { c.movePages([id(c.session, at: 2)], to: 0) }
        XCTAssertEqual(c.session.plan.slots.map(\.source), [2, 0, 1])
    }

    func testDeleteToastNumbersThePagesShown() async throws {
        let c = try window(fx.textPDF("Shown.pdf", pages: 3, label: "Shown"))
        defer { c.close() }
        step(c.session) { c.session.add(note(page: 2), actionName: "Text Box") }
        var toast: String?
        await swapped(c) {
            step(c.session) { c.duplicatePages([id(c.session, at: 0)]) }
            // The viewer still shows 3 pages: the last one is page 3 there, page 4 in the session.
            step(c.session) { c.deletePages([id(c.session, at: 3)]) }
            toast = c.ui.toast?.text
        }
        XCTAssertEqual(toast, "Deleted page 3 and its text box. ⌘Z to undo.")
    }

    func testChangeCountThroughTheWindow() throws {
        let c = try window(fx.textPDF("Dot.pdf", pages: 2, label: "Dot"))
        defer { c.close() }
        step(c.session) { c.session.add(note(page: 1), actionName: "Text Box") }
        XCTAssertEqual(c.changeCount(onPage: 0), 0)
        XCTAssertEqual(c.changeCount(onPage: 1), 1)
    }

    func testDeleteToastNamesWhatWentWithThePage() throws {
        let sig = try XCTUnwrap(Signature.drawn(strokes: [[CGPoint(x: 0, y: 0), CGPoint(x: 40, y: 20)]]))
        let signature = Overlay(page: 2, rect: .zero, rotation: 0, kind: .signature(sig))
        let initials = Overlay(page: 2, rect: .zero, rotation: 0, kind: .initials(sig))
        let box = note(page: 2)
        typealias W = DocumentWindowController
        XCTAssertNil(W.deletedMessage(pages: [2], removed: []))
        XCTAssertEqual(W.deletedMessage(pages: [2], removed: [signature]), "Deleted page 3 and its signature. ⌘Z to undo.")
        XCTAssertEqual(W.deletedMessage(pages: [2], removed: [initials]), "Deleted page 3 and its initials. ⌘Z to undo.")
        XCTAssertEqual(W.deletedMessage(pages: [2], removed: [box]), "Deleted page 3 and its text box. ⌘Z to undo.")
        XCTAssertEqual(W.deletedMessage(pages: [2], removed: [signature, signature]),
                       "Deleted page 3 and its 2 signatures. ⌘Z to undo.")
        XCTAssertEqual(W.deletedMessage(pages: [2], removed: [signature, box, box]),
                       "Deleted page 3, a signature and 2 text boxes. ⌘Z to undo.")
        XCTAssertEqual(W.deletedMessage(pages: [0, 4], removed: [box]), "Deleted 2 pages and a text box. ⌘Z to undo.")
        XCTAssertEqual(W.deletedMessage(pages: [0, 4], removed: [signature, initials, box]),
                       "Deleted 2 pages, a signature, initials and a text box. ⌘Z to undo.")
    }

    // MARK: the mouse and keys while pages change

    /// Lays the window out at 100% with `point` (user space) on viewer page `index` in view.
    private func show(_ c: DocumentWindowController, page index: Int, at point: CGPoint) throws {
        c.window?.layoutIfNeeded()
        c.pdfView.autoScales = false
        c.pdfView.scaleFactor = 1
        c.pdfView.layoutDocumentView()
        let page = try XCTUnwrap(c.pdfView.document?.page(at: index))
        c.pdfView.go(to: PDFDestination(page: page, at: point))
    }

    /// A mouse event at `point` (user space) on viewer page `index`, as the view is now.
    private func mouse(_ c: DocumentWindowController, _ type: NSEvent.EventType, page index: Int,
                       at point: CGPoint) throws -> NSEvent {
        let view = c.pdfView
        let page = try XCTUnwrap(view.document?.page(at: index))
        let inView = view.convert(point, from: page)
        return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(inView, to: nil), modifierFlags: [],
                                                timestamp: 0, windowNumber: c.window?.windowNumber ?? 0, context: nil,
                                                eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func key(_ c: DocumentWindowController, _ code: UInt16) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                       windowNumber: c.window?.windowNumber ?? 0, context: nil, characters: "",
                                       charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
    }

    func testPagesSwappedInMidDragPutTheOverlayBack() async throws {
        let c = try window(fx.textPDF("Drag.pdf", pages: 3, label: "Drag"))
        defer { c.close() }
        let ov = note(page: 0)
        step(c.session) { c.session.add(ov, actionName: "Text Box") }
        let center = CGPoint(x: ov.rect.midX, y: ov.rect.midY)
        try show(c, page: 0, at: center)
        let down = try mouse(c, .leftMouseDown, page: 0, at: center)
        let drag = try mouse(c, .leftMouseDragged, page: 0, at: CGPoint(x: center.x + 40, y: center.y - 30))
        let up = try mouse(c, .leftMouseUp, page: 0, at: CGPoint(x: center.x + 40, y: center.y - 30))
        c.pdfView.mouseDown(with: down)
        XCTAssertEqual(c.pdfView.selectedID, ov.id)
        // Undo or redo of a page action, or the failure walk-back, can land while the mouse is still down.
        await swapped(c) { step(c.session) { c.movePages([id(c.session, at: 0)], to: 3) } }
        step(c.session) {
            c.pdfView.mouseDragged(with: drag)
            c.pdfView.mouseUp(with: up)
        }
        XCTAssertEqual(c.session.overlays.map(\.page), [2], "never written with the old page number")
        XCTAssertEqual(c.session.overlays.first?.rect, ov.rect, "the drag was dropped")
        XCTAssertEqual(drawnPage(c, ov.id), 2)
        let drawn = c.pdfView.document?.page(at: 2)?.annotations.compactMap { $0 as? OverlayAnnotation }.first
        XCTAssertEqual(drawn?.overlay, c.session.overlays.first, "no leftover preview")
    }

    func testPagesSwappedInMidDragLeaveThePieceAlone() async throws {
        let c = try window(fx.textPDF("Lift.pdf", pages: 3, label: "Lift"))
        defer { c.close() }
        c.pdfView.tool = .editText
        let item = try XCTUnwrap(c.session.items(onPage: 0).first)
        let info = try XCTUnwrap(c.session.pageInfo(0))
        let center = CGPoint(x: item.rect.midX, y: item.rect.midY).applying(info.toUserSpace)
        try show(c, page: 0, at: center)
        let down = try mouse(c, .leftMouseDown, page: 0, at: center)
        let lift = try mouse(c, .leftMouseDragged, page: 0, at: CGPoint(x: center.x + 40, y: center.y))
        let drag = try mouse(c, .leftMouseDragged, page: 0, at: CGPoint(x: center.x + 80, y: center.y))
        let up = try mouse(c, .leftMouseUp, page: 0, at: CGPoint(x: center.x + 80, y: center.y))
        c.pdfView.mouseDown(with: down)
        c.pdfView.mouseDragged(with: lift)
        await swapped(c) { step(c.session) { c.movePages([id(c.session, at: 0)], to: 3) } }
        step(c.session) {
            c.pdfView.mouseDragged(with: drag)
            c.pdfView.mouseUp(with: up)
        }
        XCTAssertTrue(c.session.moves.isEmpty, "nothing moved on whatever page now sits at the old number")
        XCTAssertEqual(c.session.history.entries.last?.kind, .pages)
    }

    func testArrowsNudgeAsTheTurnedPageIsShown() async throws {
        let url = fx.url("Turned.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        ctx.beginPDFPage(nil)
        ctx.draw(fx.noise(width: 40, height: 20), in: CGRect(x: 72, y: 550, width: 100, height: 50))
        ctx.endPDFPage()
        ctx.closePDF()
        let c = try window(url)
        defer { c.close() }
        await swapped(c) { step(c.session) { c.rotatePages([id(c.session, at: 0)], by: 90) } }
        c.pdfView.tool = .editText
        let image = try XCTUnwrap(c.session.items(onPage: 0).first { $0.kind == .image })
        let info = try XCTUnwrap(c.session.pageInfo(0))
        let center = CGPoint(x: image.rect.midX, y: image.rect.midY).applying(info.toUserSpace)
        try show(c, page: 0, at: center)
        c.pdfView.mouseDown(with: try mouse(c, .leftMouseDown, page: 0, at: center))
        c.pdfView.mouseUp(with: try mouse(c, .leftMouseUp, page: 0, at: center))
        XCTAssertEqual(c.pdfView.selectedItem, image)
        // Turned a quarter clockwise: the original's top is on the right of the screen, its left at the top.
        step(c.session) { c.pdfView.keyDown(with: try! key(c, 124)) }   // →
        let right = try XCTUnwrap(c.session.moves.first?.offset)
        XCTAssertEqual(right.width, 0, accuracy: 0.001)
        XCTAssertEqual(right.height, -1, accuracy: 0.001, "→ moves it up the original, which is right on screen")
        step(c.session) { c.pdfView.keyDown(with: try! key(c, 125)) }   // ↓
        let both = try XCTUnwrap(c.session.moves.first?.offset)
        XCTAssertEqual(both.width, 1, accuracy: 0.001, "↓ moves it right on the original, which is down on screen")
        XCTAssertEqual(both.height, -1, accuracy: 0.001)
    }

    func testTextBoxFormatAndFieldsWaitForTheRearrangedPages() async throws {
        let c = try window(fx.formPDF("Fill.pdf", pages: 2))
        defer { c.close() }
        let ov = note(page: 0)
        step(c.session) { c.session.add(ov, actionName: "Text Box") }
        c.pdfView.select(ov.id)
        var bold: Bool?, entries = 0, toast: String?
        await swapped(c) {
            step(c.session) { c.rotatePages([id(c.session, at: 0)], by: 90) }
            entries = c.session.history.entries.count
            step(c.session) {
                c.updateSelectedTextBox { $0.bold = true }
                c.setFields(["First Name": "Ada"], actionName: "Fill My Info", summary: "Filled 1 field", page: 0)
            }
            bold = c.session.overlay(ov.id)?.textBox?.bold
            toast = c.ui.toast?.text
            entries = c.session.history.entries.count - entries
        }
        XCTAssertEqual(bold, false, "formatted through the old viewer page otherwise")
        XCTAssertEqual(entries, 0, "no History entry by an old page number")
        XCTAssertNotEqual(c.currentForm()["First Name"], "Ada")
        XCTAssertEqual(toast, "One moment: the pages are still being rearranged")
        step(c.session) { c.updateSelectedTextBox { $0.bold = true } }
        XCTAssertEqual(c.session.overlay(ov.id)?.textBox?.bold, true)
    }

    func testRotateFromMenuOnlyUsesTheSelectionItCanSee() throws {
        let c = try window(fx.textPDF("Menu.pdf", pages: 3, label: "Menu"))
        defer { c.close() }
        c.window?.layoutIfNeeded()
        c.showPanel(.pages)
        c.setEditingPages(true)
        let last = id(c.session, at: 2)
        c.clickPage(last, command: false, shift: false)
        c.goToPage(0)
        c.ui.currentPage = 0
        step(c.session) { c.rotateFromMenu(by: 90) }
        XCTAssertEqual(c.session.plan.slots.map(\.turn), [0, 0, 90], "the Pages panel is open: its selection")
        c.showPanel(.sign)
        XCTAssertTrue(c.ui.editingPages, "Edit mode stays on behind another panel")
        step(c.session) { c.rotateFromMenu(by: 90) }
        XCTAssertEqual(c.session.plan.slots.map(\.turn), [90, 0, 90], "another panel: the page in view")
        c.showPanel(.pages)
        c.ui.isFolded = true
        step(c.session) { c.rotateFromMenu(by: 90) }
        XCTAssertEqual(c.session.plan.slots.map(\.turn), [180, 0, 90], "sidebar folded: the page in view")
    }

    func testDropUsesItsTargetInThePagesShownWhenItLands() async throws {
        let c = try window(fx.textPDF("Drop.pdf", pages: 3, label: "Drop"))
        defer { c.close() }
        c.setEditingPages(true)
        let first = id(c.session, at: 0), middle = id(c.session, at: 1), last = id(c.session, at: 2)
        let token = c.beginPageDrag(last)
        c.updatePageDrop(over: middle, before: true)
        var deliver: (@MainActor @Sendable (String?) -> Void)?
        XCTAssertTrue(c.dropPages { done in deliver = done })
        // The dragged item's token loads asynchronously; a delete's pages are swapped in before it does.
        await swapped(c) { step(c.session) { c.deletePages([first]) } }
        step(c.session) { deliver?(token) }
        XCTAssertEqual(c.session.plan.slots.map(\.source), [2, 1], "before the page it was dropped on")
    }

    func testDropWhilePagesArePendingIsRefused() async throws {
        let c = try window(fx.textPDF("Wait.pdf", pages: 3, label: "Wait"))
        defer { c.close() }
        c.setEditingPages(true)
        var dropped = true, delivered = false, toast: String?
        await swapped(c) {
            step(c.session) { c.rotatePages([id(c.session, at: 0)], by: 90) }
            _ = c.beginPageDrag(id(c.session, at: 2))
            c.updatePageDrop(over: id(c.session, at: 0), before: true)
            dropped = c.dropPages { _ in delivered = true }
            toast = c.ui.toast?.text
        }
        XCTAssertFalse(dropped)
        XCTAssertFalse(delivered, "refused when dropped, not later")
        XCTAssertEqual(toast, "One moment: the pages are still being rearranged")
        XCTAssertTrue(c.ui.draggingPages.isEmpty)
        XCTAssertEqual(c.session.plan.slots.map(\.source), [0, 1, 2])
    }
}
