import XCTest
import PDFKit
@testable import Stitch

/// What to do's ticked boxes: radio buttons count, an unticked box doesn't, and a ticked box under a white box
/// isn't mentioned.
final class AIFilledInTickedTests: XCTestCase {
    private func doc(boxes: [(page: Int, y: CGFloat, on: Bool, radio: Bool)]) throws -> PDFDocument {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let consumer = try XCTUnwrap(CGDataConsumer(data: data as CFMutableData))
        let ctx = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
        for _ in 0..<3 { ctx.beginPDFPage(nil); ctx.endPDFPage() }
        ctx.closePDF()
        let doc = try XCTUnwrap(PDFDocument(data: data as Data))
        for (i, b) in boxes.enumerated() {
            let w = PDFAnnotation(bounds: CGRect(x: 72, y: b.y, width: 16, height: 16), forType: .widget, withProperties: nil)
            w.widgetFieldType = .button
            w.widgetControlType = b.radio ? .radioButtonControl : .checkBoxControl
            w.fieldName = "Box \(i)"
            w.buttonWidgetState = b.on ? .onState : .offState
            doc.page(at: b.page)?.addAnnotation(w)
        }
        return doc
    }

    func testRadioCountsUntickedDoesnt() throws {
        let d = try doc(boxes: [(0, 500, false, false), (1, 500, true, true), (2, 500, false, true)])
        XCTAssertEqual(AIPages.done(in: d, overlays: [], covers: [:], only: nil).ticked, [2])
    }

    func testATickedBoxUnderAWhiteBoxIsLeftOut() throws {
        let d = try doc(boxes: [(0, 500, true, false), (1, 500, true, false)])
        let cover = CGRect(x: 60, y: 490, width: 100, height: 40)
        XCTAssertEqual(AIPages.done(in: d, overlays: [], covers: [1: [cover]], only: nil).ticked, [1])
    }
}
