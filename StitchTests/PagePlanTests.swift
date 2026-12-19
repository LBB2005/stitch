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
