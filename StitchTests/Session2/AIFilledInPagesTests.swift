import XCTest
import PDFKit
@testable import Stitch

/// What to do's <filled_in> list, read from the viewer's form fields: text fields by label (never value), ticked
/// boxes by page only (a box's label can be its answer), nothing under a white box or on pages not being sent.
final class AIFilledInPagesTests: XCTestCase {
    private func form() throws -> PDFDocument {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let consumer = try XCTUnwrap(CGDataConsumer(data: data as CFMutableData))
        let ctx = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
        ctx.beginPDFPage(nil); ctx.endPDFPage(); ctx.beginPDFPage(nil); ctx.endPDFPage(); ctx.closePDF()
        let doc = try XCTUnwrap(PDFDocument(data: data as Data))
        func text(_ name: String, _ value: String, _ y: CGFloat, page: Int) {
            let w = PDFAnnotation(bounds: CGRect(x: 72, y: y, width: 200, height: 22), forType: .widget, withProperties: nil)
            w.widgetFieldType = .text
            w.fieldName = name
            w.widgetStringValue = value
            doc.page(at: page)?.addAnnotation(w)
        }
        text("First Name", "ZEDVALUE", 700, page: 0)
        text("Social Security Number", "123-45-6789", 600, page: 0)
        text("Employer", "Acme", 700, page: 1)
        let box1 = PDFAnnotation(bounds: CGRect(x: 72, y: 500, width: 16, height: 16), forType: .widget, withProperties: nil)
        box1.widgetFieldType = .button
        box1.widgetControlType = .checkBoxControl
        box1.fieldName = "Tobacco use: Yes"
        box1.buttonWidgetState = .onState
        doc.page(at: 0)?.addAnnotation(box1)
        return doc
    }

    func testLabelsOfTextFieldsAndPagesOfTickedBoxes() throws {
        let done = AIPages.done(in: try form(), overlays: [], covers: [:], only: nil)
        XCTAssertEqual(done.fields.map(\.label), ["First Name", "Social Security Number", "Employer"])
        XCTAssertEqual(done.fields.map(\.page), [1, 1, 2])
        XCTAssertEqual(done.ticked, [1])
        let sent = AIAnalysis.prepare(.toDo, title: "Form", pages: [AIAnalysis.Page(number: 1, text: "Form")], done: done)
        XCTAssertTrue(sent.prompt.contains("ticked box (p. 1)"), sent.prompt)
        XCTAssertFalse(sent.prompt.contains("Tobacco"), "a box's label can be its answer")
        XCTAssertFalse(sent.prompt.contains("ZEDVALUE"))
    }

    func testNothingUnderAWhiteBoxOrOnPagesNotSent() throws {
        let cover = CGRect(x: 60, y: 590, width: 300, height: 40)
        let done = AIPages.done(in: try form(), overlays: [], covers: [0: [cover]], only: [1])
        XCTAssertEqual(done.fields.map(\.label), ["First Name"], "SSN is under a white box, Employer is on page 2")
        XCTAssertEqual(done.ticked, [1])
    }
}
