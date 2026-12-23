import PDFKit
import XCTest
@testable import Stitch

/// MuPDF's field list cuts names at 255 bytes, so a field whose name is longer (deeply nested names, or a CJK
/// name of 90 characters) matched nothing and its value was silently left out of the saved copy.
final class LongFieldNameTests: XCTestCase {
    func testALongFieldNameIsFilledInTheSavedCopy() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let long = "Applicant_" + String(repeating: "Section_", count: 32) + "FamilyName"
        let cjk = String(repeating: "申請者氏名", count: 18)
        let blank = fx.textPDF("Long.pdf", pages: 1, label: "Application")
        let doc = try XCTUnwrap(PDFDocument(url: blank))
        let page = try XCTUnwrap(doc.page(at: 0))
        for (i, name) in [long, cjk, "Short"].enumerated() {
            let w = PDFAnnotation(bounds: CGRect(x: 72, y: 600 - CGFloat(i) * 40, width: 240, height: 22), forType: .widget,
                                  withProperties: nil)
            w.widgetFieldType = .text
            w.fieldName = name
            w.font = NSFont.systemFont(ofSize: 12)
            page.addAnnotation(w)
        }
        let form = fx.url("LongForm.pdf")
        XCTAssertTrue(doc.write(to: form))
        XCTAssertGreaterThan(long.utf8.count, 255)
        XCTAssertGreaterThan(cjk.utf8.count, 255)

        let work = fx.dir.appendingPathComponent("work", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        var request = SaveCopy.Request(original: form, password: nil, fallbackFolder: fx.dir, workDir: work)
        request.formValues = [long: "Smith", cjk: "山田", "Short": "ok"]
        let out = try SaveCopy.run(request)
        let saved = try XCTUnwrap(PDFDocument(url: out.url))
        XCTAssertEqual(FormBridge.values(in: saved)[long], "Smith")
        XCTAssertEqual(FormBridge.values(in: saved)[cjk], "山田")
        XCTAssertEqual(FormBridge.values(in: saved)["Short"], "ok")
    }

    func testAFieldThatIsntThereIsStillSkipped() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let form = fx.formPDF("Form.pdf")
        let work = fx.dir.appendingPathComponent("work", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        var request = SaveCopy.Request(original: form, password: nil, fallbackFolder: fx.dir, workDir: work)
        request.formValues = ["No Such Field": "x", "Email": "a@b.c"]
        let out = try SaveCopy.run(request)
        XCTAssertEqual(FormBridge.values(in: try XCTUnwrap(PDFDocument(url: out.url)))["Email"], "a@b.c")
    }
}
