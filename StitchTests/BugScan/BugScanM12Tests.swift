import AppKit
import SwiftUI
import Vision
import XCTest
@testable import Stitch

/// M12: a Merge from Arrange (or a Split from Done) that fails goes back to that screen and sets `banner`, but only
/// Home draws `BannerView`, so the person is sent back with no explanation.
@MainActor
final class BugScanM12Tests: XCTestCase {
    var fx: Fixtures!
    var prefs: Preferences!

    override func setUpWithError() throws {
        fx = try Fixtures()
        let defaults = UserDefaults(suiteName: "StitchBugScanM12Tests")!
        defaults.removePersistentDomain(forName: "StitchBugScanM12Tests")
        prefs = Preferences(defaults: defaults)
        prefs.saveFolder = fx.url("Saved")
        try FileManager.default.createDirectory(at: prefs.saveFolder, withIntermediateDirectories: true)
        prefs.ocr = false
        prefs.shrink = false
        prefs.stripLocation = false
    }
    override func tearDown() { fx.cleanUp() }

    private func wait(_ model: AppModel, until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(60)
        while !condition(), Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Letters only, lowercased, so OCR's line breaks and curly quotes don't matter.
    private func letters(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.lowercaseLetters.contains($0) }.map(Character.init))
    }

    /// Hosts `view` in an off-screen window, draws it, and reads the text it shows (Vision), as letters only.
    private func shownText<V: View>(_ view: V, model: AppModel) async throws -> String {
        let host = NSHostingView(rootView: view.environment(model).environment(prefs))
        host.frame = NSRect(x: 0, y: 0, width: PanelController.width, height: 700)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = .white
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        host.layoutSubtreeIfNeeded()
        // Drawn at 3x: Vision misses the panel's 11-point text at 1x.
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width) * 3,
                                                 pixelsHigh: Int(host.bounds.height) * 3, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: rep)
        // The panel has no background of its own: put it on white, or Vision reads black text on transparent black.
        let drawn = try XCTUnwrap(rep.cgImage)
        let ctx = try XCTUnwrap(CGContext(data: nil, width: drawn.width, height: drawn.height, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(.white)
        ctx.fill(CGRect(x: 0, y: 0, width: drawn.width, height: drawn.height))
        ctx.draw(drawn, in: CGRect(x: 0, y: 0, width: drawn.width, height: drawn.height))
        let image = try XCTUnwrap(ctx.makeImage())
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return letters(lines.joined(separator: " "))
    }

    private func arrangedModel() async throws -> AppModel {
        let model = AppModel(prefs: prefs)
        model.add([fx.textPDF("Lecture 1.pdf", pages: 1, label: "One"), fx.textPDF("Lecture 2.pdf", pages: 1, label: "Two")])
        model.startMerge()
        try await wait(model) { model.screen == .arrange }
        XCTAssertEqual(model.screen, .arrange, "fixture: never reached Arrange")
        return model
    }

    /// Merge from Arrange when the save folder is gone (an unplugged drive): back on Arrange, the error must show.
    func testFailedMergeFromArrangeShowsTheError() async throws {
        let model = try await arrangedModel()
        try FileManager.default.removeItem(at: prefs.saveFolder)

        model.merge()
        try await wait(model) { model.screen != .working }

        XCTAssertEqual(model.screen, .arrange)
        guard case .error(let message) = model.banner else {
            return XCTFail("fixture: the merge into a missing folder didn't fail (banner: \(String(describing: model.banner)))")
        }
        let text = try await shownText(ArrangeView(), model: model)
        XCTAssertTrue(text.contains("arrangepages"), "probe: couldn't read the Arrange screen: \(text)")
        XCTAssertTrue(message.contains("because either the former"), "fixture: unexpected error \(message)")
        XCTAssertTrue(text.contains("becauseeithertheformer"),
                      "Arrange doesn't show why the merge failed (\"\(message)\"); it shows: \(text)")
    }

    /// The Done screen (where a Split into Parts fails back to) must draw an error banner too.
    func testDoneShowsAnErrorBanner() async throws {
        let model = try await arrangedModel()
        model.merge()
        try await wait(model) { model.screen != .working }
        XCTAssertEqual(model.screen, .done, "fixture: the merge didn't finish")

        model.banner = .error("Couldn't split: the disk is full.")
        let text = try await shownText(DoneView(controller: PanelController(model: model)), model: model)
        XCTAssertTrue(text.contains("revealinfinder"), "probe: couldn't read the Done screen: \(text)")
        XCTAssertTrue(text.contains("diskisfull"),
                      "Done doesn't show the error; it shows: \(text)")
    }
}
