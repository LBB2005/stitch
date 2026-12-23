import PDFKit
import XCTest
@testable import Stitch

/// Acrobat's "pick one" check boxes (one field name, a different export value per box): a ticked first box was
/// read as "Off" (the last box won), so the tick wasn't saved, didn't count as an edit, and a rebuild unticked it;
/// putting values back ticked every box.
final class PickOneCheckboxTests: XCTestCase {
    private func form() -> (PDFDocument, PDFAnnotation, PDFAnnotation) {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        ctx.endPDFPage()
        ctx.closePDF()
        let doc = PDFDocument(data: data as Data)!
        let page = doc.page(at: 0)!
        let boxes = ["Male", "Female"].enumerated().map { i, state -> PDFAnnotation in
            let w = PDFAnnotation(bounds: CGRect(x: 72 + CGFloat(i) * 60, y: 700, width: 14, height: 14), forType: .widget,
                                  withProperties: nil)
            w.widgetFieldType = .button
            w.widgetControlType = .checkBoxControl
            w.fieldName = "Sex"
            w.buttonWidgetStateString = state
            w.buttonWidgetState = .offState
            page.addAnnotation(w)
            return w
        }
        return (doc, boxes[0], boxes[1])
    }

    func testATickedFirstBoxIsReadAsItsValue() {
        let (doc, male, _) = form()
        XCTAssertEqual(FormBridge.values(in: doc)["Sex"], "Off")
        male.buttonWidgetState = .onState
        XCTAssertEqual(FormBridge.values(in: doc)["Sex"], "Male")
        XCTAssertEqual(FormBridge.changes(FormBridge.values(in: doc), from: ["Sex": "Off"]), ["Sex": "Male"],
                       "ticking it is an edit, and gets saved")
    }

    func testPuttingAValueBackTicksOnlyItsOwnBox() {
        let (doc, male, female) = form()
        FormBridge.apply(["Sex": "Male"], to: doc.page(at: 0)!)
        XCTAssertEqual(male.buttonWidgetState, .onState)
        XCTAssertEqual(female.buttonWidgetState, .offState)
        FormBridge.apply(["Sex": "Off"], to: doc.page(at: 0)!)
        XCTAssertEqual(male.buttonWidgetState, .offState)
    }

    func testAnOrdinaryCheckBoxStillWorks() {
        let (doc, male, female) = form()
        female.fieldName = "Agree"
        female.buttonWidgetStateString = ""
        male.fieldName = "Other"
        female.buttonWidgetState = .onState
        XCTAssertEqual(FormBridge.values(in: doc)["Agree"], "Yes")
        FormBridge.apply(["Agree": "Off"], to: doc.page(at: 0)!)
        XCTAssertEqual(female.buttonWidgetState, .offState)
        FormBridge.apply(["Agree": "Yes"], to: doc.page(at: 0)!)
        XCTAssertEqual(female.buttonWidgetState, .onState)
    }
}
