# Loop 1 progress

Each pass appends one entry. RED blocks hold the failing output of a repro test before its fix.


## Pass: H3 verified
- Changed: StitchTests/BugScan/BugScanH3Tests.swift (new): merges two PDFs through Pipeline.prepare + Pipeline.merge (shrink off) and reads the output back with CoreGraphics (/Outlines present) and PDFKit (labels Alpha, Beta; targets pages 0 and 2).
- Test: BugScanH3Tests.testMergedPDFHasOneBookmarkPerFileAtItsFirstPage passed, already fixed by 464dc38 (PDFTools.save swaps two pages and back before writing so PDFKit keeps the new outline).
- check.sh: not run (verify pass, no app code changed).
- Next: H7 is the next verify line, then H1.

## Pass: H7 verified
- Changed: StitchTests/BugScan/BugScanH7Tests.swift (new): opens an EditSession on a symlink to Lease.pdf, builds the Save Copy As request with session.saveRequest(exactDestination: real file) and runs SaveCopy.run; also through a symlinked folder, and with the link as another tab's protected original.
- Test: BugScanH7Tests.testSaveCopyAsOntoTheRealFileOfASymlinkedOriginalIsRefused passed (all three throw wouldReplaceOriginal, the original's digest is unchanged), already fixed by 8691421 (sameFile resolves symlinks before comparing file identity).
- check.sh: not run (verify pass, no app code changed).
- Next: the scan's SUSPECTED "original moved in Finder while the tab is open" variant isn't covered by H7's status; it is not a listed bug. M7 is the next verify line, then H1.

## RED M7
```
BugScanM7Tests.swift:71: error: XCTAssertEqual failed: ("[[Optional(0), Optional(1), Optional(2)], [], [Optional(0), Optional(1), Optional(2)]]") is not equal to ("[[Optional(0), Optional(1), Optional(2)], [Optional(0), Optional(1), Optional(2)], [Optional(0), Optional(1), Optional(2)]]")
BugScanM7Tests.swift:74: error: XCTAssertEqual failed: ("6") is not equal to ("9")
BugScanM7Tests.swift:84: error: XCTAssertEqualWithAccuracy failed: ("700.0") is not equal to ("660.0") +/- ("0.5")
** TEST FAILED **
```
The links that survive do resolve to page objects (fe41b73 fixed the "points nowhere" part), but the links on the rotated page are dropped and the target point ignores the crop box origin, both listed in M7's write-up.

## Pass: M7 fixed
- Changed: Stitch/Engine/PDFShrinker.swift: restoreLinks maps each link's rect and target point through PDFTools.drawingTransform (the same crop + turn the redraw uses) instead of skipping rotated pages and only offsetting the rect; unspecified destination coordinates are left as they are.
- Test: BugScanM7Tests.testShrunkLinksBetweenPagesStillGoToTheirPages red -> green (the "points nowhere" part was already fixed by fe41b73; the rotated-page and crop-origin parts were still broken).
- check.sh: PASS C1, PASS C2 (234 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), PASS C4, PASS C5, FAIL C6 (other bugs still open, expected).
- Next: no verify lines left; H1 is the first open line.

## RED H1
```
BugScanH1Tests.swift:60: error: -[StitchTests.BugScanH1Tests testChangeMadeWhileSavingStaysUnsaved] : XCTAssertTrue failed - the text box added during the save isn't in the copy, so it's still unsaved
BugScanH1Tests.swift:61: error: -[StitchTests.BugScanH1Tests testChangeMadeWhileSavingStaysUnsaved] : XCTAssertTrue failed
** TEST FAILED **
```
The copy holds only "Before Save" (the request taken at ⌘S), but didSave stores the change count at the end of the save, so the text box added meanwhile counts as saved.

## Pass: H1 fixed
- Changed: Stitch/Document/EditSession.swift: `SavePoint` (change count, form values, last applied History entry) taken with the request; `didSave(to:fileID:at:)` marks only that as saved. Stitch/Document/DocumentWindowController.swift: `save` takes the point right after building the request and passes it to didSave; the close sheet's Save Copy calls refreshDirty after the save and only sets closeConfirmed if clean, so performClose asks again. Stitch/Engine/HistoryLog.swift: `saved(_:afterEntry:)` puts the "Saved" marker after the entry the copy holds (none if that entry was since replaced).
- Test: BugScanH1Tests.testChangeMadeWhileSavingStaysUnsaved red -> green
- check.sh: PASS C1, PASS C2 (235 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), PASS C4, PASS C5, FAIL C6 (other bugs still open, expected).
- Next: the close-path re-ask isn't covered by a test (it needs an alert sheet); the quit review (DocumentController.reviewBeforeQuit) still quits after its saves finish, as the write-up didn't ask to change it. H2 is the next open line.

## RED H2
```
BugScanH2Tests.swift:99: error: -[StitchTests.BugScanH2Tests testOCRKeepsACommentOnAScannedPage] : XCTAssertGreaterThan failed: ("0") is not greater than ("20") - the comment is gone after OCR
BugScanH2Tests.swift:80: error: -[StitchTests.BugScanH2Tests testShrinkKeepsFilledFieldsAndComments] : XCTAssertGreaterThan failed: ("0") is not greater than ("20") - the filled value is gone after shrinking
BugScanH2Tests.swift:81: error: -[StitchTests.BugScanH2Tests testShrinkKeepsFilledFieldsAndComments] : XCTAssertGreaterThan failed: ("0") is not greater than ("20") - the comment is gone after shrinking
BugScanH2Tests.swift:83: error: -[StitchTests.BugScanH2Tests testShrinkKeepsFilledFieldsAndComments] : XCTAssertTrue failed - shrunk page text: Application page 1
BugScanH2Tests.swift:84: error: -[StitchTests.BugScanH2Tests testShrinkKeepsFilledFieldsAndComments] : XCTAssertTrue failed - shrunk page text: Application page 1
** TEST FAILED **
```
The source shows the filled field and the FreeText comment (fixture checks pass); PDFShrinker.render and OCRService.makeSearchable output nothing in either box.

## Pass: H2 fixed
- Changed: Stitch/Engine/PDFAssembler.swift: `PDFTools.hasDrawnAnnotations` (CoreGraphics scan for any annotation but Link/Popup) and `PDFTools.flattenedCopy(of:pages:workDir:)` (MuPDF bake into a work-folder copy; nil when there's nothing to flatten or the file needs a password). Stitch/Engine/PDFShrinker.swift: render redraws from the flattened copy; links are still restored from the original. Stitch/Engine/OCRService.swift: pages being replaced are rendered and redrawn from the flattened copy (checked only on those pages); untouched pages keep their live annotations.
- Test: BugScanH2Tests.testShrinkKeepsFilledFieldsAndComments and testOCRKeepsACommentOnAScannedPage red -> green
- check.sh: PASS C1, PASS C2 (237 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (flaky, not this fix: "H1/M7 is marked fixed with no 'Fix …:' commit" though both commits exist; `git log | grep -q` under `set -o pipefail` sometimes fails with SIGPIPE. Running the C4 block 3 times on the same tree gave PASS, FAIL, FAIL. check.sh is locked, so it's left as it is), PASS C5, FAIL C6 (other bugs still open, expected).
- Next: flattening makes fields on shrunk output non-editable (they're drawn into the page), as the write-up proposed. A password-protected input that MuPDF can't open without a password is drawn unflattened, as before. H4 is the next open line. The C4 flake may need Liam to change check.sh (e.g. `grep -c` or `grep … >/dev/null` instead of `grep -q`).

## RED H4
```
BugScanH4Tests.swift:71: error: -[StitchTests.BugScanH4Tests testRendersRunningAtOnceDontShareStampFiles] : XCTAssertEqual failed: ("40") is not equal to ("0") - renders running at once broke each other: ["page 1 lost its edit: ", "render failed: cannot open …/text-536833A5-AD01-48D3-8EBD-4E524707983A.pdf: No such file or directory", "render failed: cannot open …/text-A33E0D28-3A88-4C42-BDA8-1EFFAB9A2684.pdf: No such file or directory", "render failed: no objects found"]
BugScanH4Tests.swift:97: error: -[StitchTests.BugScanH4Tests testSupersededRebuildsStopAndLeaveNoWorkingCopies] : XCTAssertEqual failed: ("["working-3.pdf", "working-1.pdf", "working-2.pdf", "working-0.pdf"]") is not equal to ("["working-0.pdf", "working-3.pdf"]") - superseded rebuilds left their working copies behind
** TEST FAILED **
```
Concurrent SaveCopy.render calls on one request delete or half-write each other's `text-<edit id>.pdf` (40 of 48 renders broke); two superseded rebuilds ran to the end and left working-1/2.pdf.

## Pass: H4 fixed
- Changed: Stitch/Engine/StampRenderer.swift: text and overlay stamps are written under a fresh `UUID()` name (not the edit/overlay id) and deleted with `defer`, so a save and a rebuild rendering the same edits in one work folder never touch each other's files. Stitch/Document/EditSession.swift: rebuildWorkingCopy keeps the detached task's handle and passes the outer task's cancellation to it (`withTaskCancellationHandler`), checks cancellation before writing, and a superseded rebuild deletes the working copy it wrote.
- Test: BugScanH4Tests.testRendersRunningAtOnceDontShareStampFiles and testSupersededRebuildsStopAndLeaveNoWorkingCopies red -> green
- check.sh: PASS C1, PASS C2 (239 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), PASS C4, PASS C5, FAIL C6 (other bugs still open, expected).
- Next: H5 (superseded rebuild's pages) is next; EditSession already keeps `pendingPages` across rebuilds, so H5 may turn out partly fixed — check with a test first. `isRebuilding` is still only cleared by the winning rebuild, as before.

## Pass: H5 verified
- Changed: StitchTests/BugScan/BugScanH5Tests.swift (new). No app code: bb529c6 added `pendingPages` to EditSession (each rebuild adds its pages; the winning one hands the viewer all of them and clears it; a failure keeps them), which is the write-up's proposed fix.
- Test: BugScanH5Tests.testQuickSecondEditStillRefreshesTheFirstPage and testWalkingHistoryBackRefreshesEveryUndoneEditsPage passed, already fixed (through a real DocumentWindowController: the viewer gets pages [0, 2] in one delivery and shows the new / reverted text on both).
- check.sh: not run (verify pass, no app change).
- Next: H6 is the next open line.

## RED H6
```
BugScanH6Tests.swift:75: error: -[StitchTests.BugScanH6Tests testCancelledJPEGConversionLeavesNothingBehind] : XCTAssertEqual failed: ("["Photos"]") is not equal to ("[]") - the cancelled conversion left files in the save folder
BugScanH6Tests.swift:55: error: -[StitchTests.BugScanH6Tests testCancelledMergeSavesNothing] : failed - a cancelled merge finished as if it hadn't been cancelled
BugScanH6Tests.swift:56: error: -[StitchTests.BugScanH6Tests testCancelledMergeSavesNothing] : XCTAssertEqual failed: ("["Merged.pdf"]") is not equal to ("[]") - the cancelled merge still landed in the save folder
BugScanH6Tests.swift:111: error: -[StitchTests.BugScanH6Tests testLateCancelDoesNotDerailTheNextJob] : XCTAssertEqual failed: ("Optional(Stitch.AppModel.Screen.home)") is not equal to ("Optional(Stitch.AppModel.Screen.done)") - the first job's late unwind moved the panel off the second job's Working screen
** TEST FAILED **
```
Cancel during OCR's last page still moves Merged.pdf into the save folder; a cancelled JPEG run keeps its new folder and the JPEGs written; Convert, Cancel, Convert: the first job's unwind sends the panel to Home while the second is still working.

## Pass: H6 fixed
- Changed: Stitch/App/AppModel.swift: `run` gives each job an id (`jobID`); progress updates and the completion are ignored once it no longer matches (cancelJob, startOver and a newer run all replace it), and a cancelled job just returns since cancelJob already navigated. Stitch/Engine/Pipeline.swift: `Task.checkCancellation()` right before every `moveItem` and `writeJPEG`; Convert to JPEG and per-image Convert to PDF delete the outputs they wrote and their new folder when cancelled (`discard`, folder only if empty); `outputFolder` creates its folder without intermediates and takes the next free name if it already exists, so two jobs never share a folder (the cancelled job's cleanup was deleting the next job's folder).
- Test: BugScanH6Tests.testCancelledMergeSavesNothing, testCancelledJPEGConversionLeavesNothingBehind, testLateCancelDoesNotDerailTheNextJob red -> green
- check.sh: PASS C1, PASS C2 (244 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake: it says Fix H2/H4/M7 and Verify H5 are missing, but `git log --oneline | grep` finds all four), PASS C5, FAIL C6 (other bugs still open, expected).
- Next: a cancel that lands between the last check and `moveItem` can still save the file (tiny window; the panel ignores that job's result). Split from Done has no cleanup on cancel (PDFShrinker.split checks cancellation per part but keeps parts already written); the write-up didn't name it. M1 is the next open line.

## RED M1
```
BugScanM1Tests.swift:102: error: -[StitchTests.BugScanM1Tests testLateCancelDoesNotDerailTheNextRun] : XCTAssertEqual failed: ("ready") is not equal to ("done") - the first run's late unwind moved the job off the second run's Working phase
BugScanM1Tests.swift:69: error: -[StitchTests.BugScanM1Tests testSuccessArrivingAfterCancelIsDropped] : XCTAssertTrue failed - a cancelled merge still opened its result
BugScanM1Tests.swift:70: error: -[StitchTests.BugScanM1Tests testSuccessArrivingAfterCancelIsDropped] : XCTAssertEqual failed: ("done") is not equal to ("ready") - a cancelled merge still finished as Done
BugScanM1Tests.swift:71: error: -[StitchTests.BugScanM1Tests testSuccessArrivingAfterCancelIsDropped] : XCTAssertNil failed: "JobResult(title: "Merged 2 files", outputs: […/Saved/Merged – 2026-12-19 1606.pdf], pageCount: Optional(14), …)" - a cancelled merge still kept its result
BugScanM1Tests.swift:72: error: -[StitchTests.BugScanM1Tests testSuccessArrivingAfterCancelIsDropped] : XCTAssertEqual failed: ("["Merged – 2026-12-19 1606.pdf"]") is not equal to ("[]") - a cancelled merge still left its file in the save folder
** TEST FAILED **
```
Cancel clicked after the merge saved its file but before the job got back to the main actor: phase goes to Done, onFinished opens the file, and it stays in the save folder. Convert, Cancel, Convert: the first run's CancellationError sets `.ready` while the second run is still working.

## Pass: M1 fixed
- Changed: Stitch/Document/MergeJob.swift: `run` gives each run an id (`runID`); progress updates and the completion are ignored once it no longer matches (cancel, clear and a newer run replace it) or the task was cancelled, and a success that arrives then is taken back instead of setting Done and calling onFinished. Stitch/Engine/Pipeline.swift: `discard(_ result:options:)` deletes a late result's outputs and any folder the job made for them (reuses the existing private discard; never the save folder itself, only an emptied job folder).
- Test: BugScanM1Tests.testSuccessArrivingAfterCancelIsDropped and testLateCancelDoesNotDerailTheNextRun red -> green
- check.sh: PASS C1, PASS C2 (246 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake: it says Fix H2/H6/M7 and Verify H5/H7 are missing; `git log --oneline | grep` finds all five), PASS C5, FAIL C6 (other bugs still open, expected).
- Next: if the MergeJob itself is released mid-run (weak self is nil) its result is kept and not opened, as before. M2 is the next open line.

## RED M2
```
BugScanM2Tests.swift:56: error: -[StitchTests.BugScanM2Tests testSaveAndRebuildStillWorkAfterTheOriginalIsDeleted] : XCTAssertNil failed: "cannot open …/Lease.pdf: No such file or directory" - the rebuild failed once the original was gone
BugScanM2Tests.swift:57: error: -[StitchTests.BugScanM2Tests testSaveAndRebuildStillWorkAfterTheOriginalIsDeleted] : XCTAssertTrue failed - the viewer never got the edit: ["Lease page 1", "Lease page 2", "Lease page 3"]
BugScanM2Tests.swift:61: error: -[StitchTests.BugScanM2Tests testSaveAndRebuildStillWorkAfterTheOriginalIsDeleted] : XCTAssertNoThrow failed: threw error "mupdf("cannot open …/Lease.pdf: No such file or directory")" - Save Copy failed once the original was gone
BugScanM2Tests.swift:63: error: -[StitchTests.BugScanM2Tests testSaveAndRebuildStillWorkAfterTheOriginalIsDeleted] : XCTUnwrap failed: expected non-nil value of type "URL"
BugScanM2Tests.swift:84: error: -[StitchTests.BugScanM2Tests testSaveAppliesEditsToWhatWasOpenedNotToAReplacedOriginal] : failed: caught error: "mupdf("cannot find page 2 in page tree")"
** TEST FAILED **
```
With the original deleted after open, the rebuild and Save Copy both fail ("cannot open …/Lease.pdf"). With the original replaced by a 1-page PDF, Save Copy applies a page-2 edit to the new file and fails.

## Pass: M2 blocked
- Changed: nothing in Stitch/ (fix reverted). StitchTests/BugScan/BugScanM2Tests.swift removed again (`git rm`) so the suite is green; its source is below.
- Test: BugScanM2Tests.testSaveAndRebuildStillWorkAfterTheOriginalIsDeleted and testSaveAppliesEditsToWhatWasOpenedNotToAReplacedOriginal red -> green with the fix below.
- check.sh (with the fix): PASS C1, FAIL C2 (248 tests, 10 failures, all in 3 locked tests: PageActionTests.testFailedRebuildUndoesThePageAction, testFailureAfterTwoPageActionsGoesBackToTheShownPages, testFailureAfterUndoRedoesThePageAction: each times out waiting for "rebuild failed"), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake), PASS C5, FAIL C6 (expected).
- Why blocked: those three tests (StitchTests/PagePlanTests.swift around lines 759, 821, 837) force a rebuild failure by deleting the original after opening it. That is exactly the M2 bug: once rebuilds read the snapshot taken at open, deleting the original no longer breaks them, so the tests wait forever. The approaches considered: (1) save, rebuild and the layout reader all read the snapshot (the write-up's fix): breaks the three tests; (2) only Save and the layout reader read the snapshot, rebuild keeps reading the original: the repro's rebuild checks still fail, and an overwritten original would make the viewer show different pages from what Save writes, which is worse; (3) make the rebuild fail on purpose when the original is gone: special-cases the tests and keeps the bug. A fix needs a locked file changed (GOAL.md BLOCKED rule).
- Next: Liam could change those three tests to break the rebuild another way, e.g. delete `workDir/working-0.pdf` (the snapshot) instead of the original; with the fix, that makes the rebuild fail as they expect. Then re-add the test below and apply the diff below (also note: CombinePanel's `combineCurrentFile` still reads `session.original` when nothing was saved; the write-up didn't name it).

Repro test (StitchTests/BugScan/BugScanM2Tests.swift):
```swift
import PDFKit
import XCTest
@testable import Stitch

/// M2: Save Copy (`SaveCopy.render`) and the working-copy rebuild opened the original from its path on disk, not the
/// byte copy (`working-0.pdf`) taken when the tab opened. Moving or deleting the original made Save and every rebuild
/// fail; another app overwriting it made Save apply the edits to content that was never on screen.
@MainActor
final class BugScanM2Tests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func session(_ label: String, pages: Int = 3) throws -> EditSession {
        let session = try EditSession(original: fx.textPDF("\(label).pdf", pages: pages, label: label), password: nil)
        session.undoManager.groupsByEvent = false
        return session
    }

    private func edit(_ s: EditSession, page: Int, _ text: String) throws {
        let block = try XCTUnwrap(s.blocks(onPage: page).first, "page \(page) has text to edit")
        s.undoManager.beginUndoGrouping()
        s.commitText(text, for: block, editing: nil)
        s.undoManager.endUndoGrouping()
    }

    private func texts(_ url: URL) -> [String] {
        guard let doc = PDFDocument(url: url) else { return [] }
        return (0..<doc.pageCount).map { doc.page(at: $0)?.string ?? "" }
    }

    /// Waits for the rebuild a change started: the new working copy, or the error it reported.
    private func rebuilt(_ s: EditSession, _ change: () throws -> Void) async throws -> String? {
        let done = expectation(description: "rebuilt")
        var failure: String?
        s.onWorkingCopyChanged = { _, _ in done.fulfill() }
        s.onPagesChanged = { _ in done.fulfill() }
        s.onError = { failure = $0; done.fulfill() }
        try change()
        await fulfillment(of: [done], timeout: 30)
        s.onWorkingCopyChanged = nil
        s.onPagesChanged = nil
        s.onError = nil
        return failure
    }

    /// The original is moved to the Trash while its tab is open: the edits still rebuild and Save Copy still writes
    /// them, next to where the original was.
    func testSaveAndRebuildStillWorkAfterTheOriginalIsDeleted() async throws {
        let s = try session("Lease")
        defer { s.close() }
        try FileManager.default.removeItem(at: s.original)

        let rebuildError = try await rebuilt(s) { try edit(s, page: 0, "Signed by both") }
        XCTAssertNil(rebuildError, "the rebuild failed once the original was gone")
        XCTAssertTrue(texts(s.workingCopy).first?.contains("Signed by both") == true,
                      "the viewer never got the edit: \(texts(s.workingCopy))")

        var outcome: SaveCopy.Outcome?
        XCTAssertNoThrow(outcome = try SaveCopy.run(s.saveRequest(fallbackFolder: fx.url("Fallback"))),
                         "Save Copy failed once the original was gone")
        let saved = try XCTUnwrap(outcome?.url)
        let pages = texts(saved)
        XCTAssertEqual(pages.count, 3)
        XCTAssertTrue(pages.first?.contains("Signed by both") == true, "the copy lost the edit: \(pages)")
        XCTAssertTrue(pages.last?.contains("Lease page 3") == true, "the copy lost the original's pages: \(pages)")
    }

    /// Another app replaces the original with a different PDF while the tab is open: the copy saved holds what was
    /// on screen (the content at open, with the edits), not the new file's pages.
    func testSaveAppliesEditsToWhatWasOpenedNotToAReplacedOriginal() async throws {
        let s = try session("Contract")
        defer { s.close() }
        let rebuildError = try await rebuilt(s) { try edit(s, page: 1, "Amended clause") }
        XCTAssertNil(rebuildError)

        // Another app writes a different document at the same path.
        let other = fx.textPDF("Other.pdf", pages: 1, label: "Invoice")
        let replacement = try Data(contentsOf: other)
        try replacement.write(to: s.original)
        XCTAssertEqual(texts(s.original).count, 1)

        let saved = try SaveCopy.run(s.saveRequest(fallbackFolder: fx.url("Fallback"))).url
        let pages = texts(saved)
        XCTAssertEqual(pages.count, 3, "the copy was built from the replaced file: \(pages)")
        XCTAssertFalse(pages.joined().contains("Invoice"), "the copy holds the other app's content: \(pages)")
        XCTAssertTrue(pages.dropFirst().first?.contains("Amended clause") == true, "the copy lost the edit: \(pages)")
        XCTAssertTrue(pages.first?.contains("Contract page 1") == true, "the copy lost the original's pages: \(pages)")

        // A rebuild after the swap still shows the opened content too.
        let again = try await rebuilt(s) { try edit(s, page: 2, "Second change") }
        XCTAssertNil(again)
        let shown = texts(s.workingCopy)
        XCTAssertEqual(shown.count, 3, "the rebuild used the replaced file: \(shown)")
        XCTAssertFalse(shown.joined().contains("Invoice"), "the viewer shows the other app's content: \(shown)")
    }
}
```

Fix that made it pass (git diff -- Stitch):
```diff
diff --git a/Stitch/Document/EditSession.swift b/Stitch/Document/EditSession.swift
index 0e23aac..9e9771f 100644
--- a/Stitch/Document/EditSession.swift
+++ b/Stitch/Document/EditSession.swift
@@ -4,12 +4,13 @@ import PDFKit
 
 /// One open PDF and everything changed in it: the single source of truth for its document window.
 ///
-/// - `original` is read, never written. Its name only changes when the person renames it from the
-///   title (`moved(to:)`); its contents never do.
+/// - `original` is never written. Its name only changes when the person renames it from the
+///   title (`moved(to:)`); its contents never do. It's read once, at open, into `snapshot`; rebuilds and saves
+///   read the snapshot, so moving, deleting or overwriting the original while the tab is open changes nothing.
 /// - The viewer shows a working copy in the document's temp folder: the original plus `textEdits` and
 ///   `moves`, then `plan` (pages reordered, turned, deleted, duplicated), applied by MuPDF, so what you see is
 ///   what gets saved. Overlays are drawn on top of it by the viewer.
-/// - Save Copy applies everything to the original afresh and writes a new file (`SaveCopy`).
+/// - Save Copy applies everything to the snapshot afresh and writes a new file (`SaveCopy`).
 /// - Pages: callers (the viewer, the panels) speak **display** pages, the working copy's page indexes.
 ///   `textEdits`, `moves` and the caches are keyed by **source** page, the original's, so a duplicated page
 ///   shows its edits on every copy; the methods below convert at the boundary and hand back values whose
@@ -21,6 +22,9 @@ final class EditSession {
     private(set) var original: URL
     let password: String?
     let workDir: URL
+    /// The byte copy of the original taken at open (`working-0.pdf`), kept for the life of the tab: what every
+    /// rebuild and save reads. `original` only names the copy and picks its folder.
+    let snapshot: URL
     /// The original's page count.
     let sourcePageCount: Int
     let flags: MuPDFDocument.Flags
@@ -80,7 +84,7 @@ final class EditSession {
     var pageCount: Int { plan.slots.count }
     var isSigned: Bool { overlays.contains(where: \.isSigning) }
 
-    /// The original was renamed (by the person, from the title). Later rebuilds and saves read it there.
+    /// The original was renamed (by the person, from the title). Later saves are named after it and go beside it.
     func moved(to url: URL) {
         original = url
     }
@@ -89,15 +93,24 @@ final class EditSession {
     init(original: URL, password: String?) throws {
         self.original = original
         self.password = password
-        let doc = try MuPDFDocument(url: original, password: password)
+        let dir = try Workspace.makeJobDir()
+        // An APFS clone: instant, and neither the viewer nor MuPDF (which reads lazily) holds the original open,
+        // so the layout read for editing is the snapshot's too.
+        let copy = dir.appendingPathComponent("working-0.pdf")
+        let doc: MuPDFDocument
+        do {
+            try FileManager.default.copyItem(at: original, to: copy)
+            doc = try MuPDFDocument(url: copy, password: password)
+        } catch {
+            Workspace.remove(dir)
+            throw error
+        }
+        workDir = dir
         sourcePageCount = doc.pageCount
         plan = .identity(pageCount: doc.pageCount)
         flags = doc.flags
         layoutDoc = doc
-        workDir = try Workspace.makeJobDir()
-        // An APFS clone: instant, and the viewer never holds the original open.
-        let copy = workDir.appendingPathComponent("working-0.pdf")
-        try FileManager.default.copyItem(at: original, to: copy)
+        snapshot = copy
         workingCopy = copy
         // History's cursor follows UndoManager itself, so ⌘Z, the toolbar and the menu all keep it right.
         let center = NotificationCenter.default
@@ -482,7 +495,7 @@ final class EditSession {
         return sourceBlocks(edit.page).contains { $0.rect != edit.block.rect && $0.rect.intersects(laid) }
     }
 
-    /// Re-applies every text edit, move and the plan to the original in the background and hands the viewer the
+    /// Re-applies every text edit, move and the plan to the snapshot in the background and hands the viewer the
     /// result. `pages` are the original's pages that changed; `planChanged` says the pages were rearranged.
     /// Only the latest rebuild reaches the viewer, so what earlier ones changed is kept until one does: a
     /// rebuild after any page action since the last working copy swaps the whole document (`onPagesChanged`);
@@ -492,14 +505,14 @@ final class EditSession {
         if planChanged { pendingPlan = true }
         rebuild?.cancel()
         generation += 1
-        let gen = generation, edits = textEdits, moves = moves, plan = plan, original = original, password = password
+        let gen = generation, edits = textEdits, moves = moves, plan = plan, input = snapshot, password = password
         let dir = workDir
         isRebuilding = true
         rebuild = Task { [weak self] in
             let work = Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                 Result {
                     let out = dir.appendingPathComponent("working-\(gen).pdf")
-                    let doc = try MuPDFDocument(url: original, password: password)
+                    let doc = try MuPDFDocument(url: input, password: password)
                     try StampRenderer.apply(edits, to: doc, workDir: dir)
                     try PageItems.apply(moves, edits: edits, to: doc)
                     try doc.apply(plan)
@@ -525,7 +538,7 @@ final class EditSession {
                 pendingPlan = false
                 pendingPages = []
                 if whole { onPagesChanged?(url) } else { onWorkingCopyChanged?(url, shown) }
-                if old.lastPathComponent != "working-0.pdf" { try? FileManager.default.removeItem(at: old) }
+                if old != snapshot { try? FileManager.default.removeItem(at: old) }
             case .failure(let error):
                 onError?(error.localizedDescription)
             }
@@ -536,7 +549,7 @@ final class EditSession {
 
     func saveRequest(fallbackFolder: URL, exactDestination: URL? = nil, flatten: Bool = false,
                      protected: [URL] = []) -> SaveCopy.Request {
-        SaveCopy.Request(original: original, password: password, textEdits: textEdits, moves: moves, plan: plan,
+        SaveCopy.Request(original: original, source: snapshot, password: password, textEdits: textEdits, moves: moves, plan: plan,
                          formValues: formValues,
                          overlays: overlays, flatten: flatten, previousCopy: exactDestination == nil ? savedCopy : nil,
                          previousCopyID: exactDestination == nil ? savedCopyID : nil,
diff --git a/Stitch/Engine/SaveCopy.swift b/Stitch/Engine/SaveCopy.swift
index 3e5c50f..142e353 100644
--- a/Stitch/Engine/SaveCopy.swift
+++ b/Stitch/Engine/SaveCopy.swift
@@ -6,7 +6,11 @@ import Foundation
 /// can't be written (Mail attachments, read-only disks) the copy goes to the fallback folder instead.
 enum SaveCopy {
     struct Request: Sendable {
+        /// Names the copy and picks its folder; never written. Its bytes are read only when `source` is nil.
         var original: URL
+        /// What to read: the tab's snapshot of the original taken at open, so moving, deleting or overwriting the
+        /// original afterwards can't break the save or change what's in it. Nil reads `original`.
+        var source: URL? = nil
         var password: String?
         var textEdits: [TextEdit] = []
         /// Pieces of pages moved or removed (applied after the text edits, so edited text moves too).
@@ -75,7 +79,7 @@ enum SaveCopy {
 
     /// Builds the finished PDF in the work folder.
     static func render(_ r: Request) throws -> URL {
-        let doc = try MuPDFDocument(url: r.original, password: r.password)
+        let doc = try MuPDFDocument(url: r.source ?? r.original, password: r.password)
         try StampRenderer.apply(r.textEdits, to: doc, workDir: r.workDir)
         try PageItems.apply(r.moves, edits: r.textEdits, to: doc)
         if let plan = r.plan { try doc.apply(plan) }
```

## RED M3
Test: BugScanM3Tests.testLaterEditsRemovalKeepsAnEarlierEditsStamp (edit A on "The quick brown fox" grows to 6 lines over "Keep this line"; edit B then changes "Keep this line"). With A alone every line survives; with A then B, the line of A's stamp inside B's removal band is gone:
```
/Users/liamblackshaw-brown/code/stitch/StitchTests/BugScan/BugScanM3Tests.swift:39: error: -[StitchTests.BugScanM3Tests testLaterEditsRemovalKeepsAnEarlierEditsStamp] : XCTAssertTrue failed - A then B: Four erased; page text: Alpha page 1 | One | Two | Three | Five | Six | Kept this line
** TEST FAILED **
```

## Pass: M3 fixed
- Changed: Stitch/Engine/StampRenderer.swift: `apply(_ edits:)` now runs every edit's `removeText` first, then lays out and places every stamp, so a later edit's removal (which MuPDF also applies inside Form XObjects) can't erase letters of an earlier edit's stamp.
- Test: BugScanM3Tests.testLaterEditsRemovalKeepsAnEarlierEditsStamp red -> green (MuPDFTests still green)
- check.sh: PASS C1, PASS C2 (247 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake: says Fix H1/H2/H4/H6/M1/M7 and Verify H5 are missing; they're all in git log), PASS C5 (9 graded PASS), FAIL C6 (other bugs still open, expected)
- Next: M3 needs grading. Overlays (`apply(_ overlays:)`) still redact white-background boxes in order, which is intended (a cover box hides what's under it, stamps included). Next open bug: M4.

## RED M4
Test: BugScanM4Tests.testStitchsInvisibleOCRTextIsNotEditable (a scan made searchable by OCRService.makeSearchable, opened in EditSession). Find's PDFKit text and MuPDF's chars have the words, and so do the editable blocks and the movable text items:
```
/Users/liamblackshaw-brown/code/stitch/StitchTests/BugScan/BugScanM4Tests.swift:29: error: -[StitchTests.BugScanM4Tests testStitchsInvisibleOCRTextIsNotEditable] : XCTAssertTrue failed - invisible OCR text came back as editable blocks: ["Mitochondria powerhouse"]
/Users/liamblackshaw-brown/code/stitch/StitchTests/BugScan/BugScanM4Tests.swift:31: error: -[StitchTests.BugScanM4Tests testStitchsInvisibleOCRTextIsNotEditable] : XCTAssertTrue failed - invisible OCR text came back as movable text: ["Mitochondria powerhouse"]
** TEST FAILED **
```
(testTypedTextStaysEditable passes: typed text is still editable and movable.)

## Pass: M4 fixed
- Changed: Stitch/Engine/MuPDF/MuPDFDocument.swift: `Char.invisible` (MuPDF records invisible render mode with argb alpha 0; the shim already passed argb up). Stitch/Engine/TextLayout.swift: `blocks(from:)` leaves invisible characters out unless `includeInvisible`. Stitch/Engine/PageItems.swift: `textRuns` skips them, so the OCR layer isn't a movable piece and the "This page is a scan" hint can show. Stitch/Document/EditSession.swift: `readableBlocks(onPage:)` (own cache, invisible included); the To-Do refresh in DocumentWindowController+Sidebar.swift uses it so searchable scans keep their To-Do spots. Find is untouched (PDFKit text).
- Test: BugScanM4Tests.testStitchsInvisibleOCRTextIsNotEditable red -> green (testTypedTextStaysEditable green throughout)
- check.sh: PASS C1, PASS C2 (249 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake: lists Fix H1/H2/H4/H6/M3/M7 and Verify H5 as missing; they're all in git log), PASS C5 (10 graded PASS), FAIL C6 (other bugs still open, expected)
- Next: M4 needs grading. Replace on a searchable scan now gets the "This page is a scan" toast (no visible block to target), which is what M4 asks for. Next open bug: M5.

## RED M5
Test: BugScanM5Tests.testRotatedSignatureSpotMatchesTheUprightOne ("Signature: ________" at (72, 300) as shown, on a plain page and on a /Rotate 90 page, through DocumentWindowController.refreshTodo; spots compared as shown). Unrotated the spot sits on the underscores, 28 pt tall; rotated it's the whole line, ~6 pt tall:
```
BugScanM5Tests.swift:68: error: XCTAssertEqualWithAccuracy failed: ("5.89473684210526") is not equal to ("28.0") +/- ("0.5") - spot on the rotated page as shown: (72.0, 296.7799987792969, 130.0040283203125, 5.89473684210526)
BugScanM5Tests.swift:69: error: XCTAssertGreaterThan failed: ("72.0") is not greater than ("120.0") - the spot covers the label
BugScanM5Tests.swift:70: error: XCTAssertEqualWithAccuracy failed: ("72.0") is not equal to ("147.26549008018094") +/- ("2.0") - rotated vs upright (147.27, 296.78, 54.74, 28.0)
BugScanM5Tests.swift:72: error: XCTAssertEqualWithAccuracy failed: ("130.0040283203125") is not equal to ("54.73853824013156") +/- ("2.0")
** TEST FAILED **
```
(testUnrotatedSignatureSpotSitsOnTheUnderscores passes.)

## Pass: M5 fixed
- Changed: Stitch/Engine/TodoFinder.swift: `Page.rotation` (default 0); `find` turns each page's bounds, lines and fields into the upright frame (inverse of `PageGeometry.uprightTransform`), runs the existing label/blank-space logic there, maps the spots back to user space, and sorts by the upright rects. Stitch/Document/Sidebar/DocumentWindowController+Sidebar.swift: `refreshTodo` passes the shown page's `rotation` (PDFKit page of the viewer's document, so a plan turn counts too).
- Test: BugScanM5Tests.testRotatedSignatureSpotMatchesTheUprightOne red -> green (testUnrotatedSignatureSpotSitsOnTheUnderscores and SidebarTests green throughout)
- check.sh: PASS C1, PASS C2 (251 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake: lists Fix H1/H2/H4/H6/M1/M3/M4/M7 as missing; they're all in git log), PASS C5 (11 graded PASS), FAIL C6 (other bugs still open, expected)
- Next: M5 needs grading. Unrotated pages skip the conversion (identity), so their spots are exactly as before. Mark "done" checks and drop-snapping compare user-space rects grown on all sides, which a quarter turn doesn't change. Next open bug: M6.

## RED M6
Test: BugScanM6Tests.testReplaceMovesPastTheTextItInserted ("Pay the fee today or a late fee applies", Find "fee", Replace with "fees", through DocumentWindowController.replaceCurrent and the rebuild's refreshFind). After the first Replace the cursor stays on the inserted "fees", and the second Replace turns it into "feess":
```
BugScanM6Tests.swift:69: error: XCTAssertEqual failed: ("Optional(0)") is not equal to ("Optional(1)") - the cursor moves on to the next match, not the inserted "fees" (results: ["fee", "fee"])
BugScanM6Tests.swift:74: error: XCTAssertEqual failed: ("Pay the feess today or a late fee applies") is not equal to ("Pay the fees today or a late fees applies") - the second Replace changes the second fee
BugScanM6Tests.swift:76: error: XCTAssertFalse failed - re-replaced the inserted text: Pay the feess today or a late fee applies
** TEST FAILED **
```

## Pass: M6 fixed
- Changed: Stitch/Document/Sidebar/DocumentWindowController+Sidebar.swift: `replaceCurrent` works out which result comes first after the inserted text (the block's first result + the new text's matches that start before the end of the replacement) and stores it in `FindState.next`; `runFind(keep: true)` selects it (wrapping to the first result) when the rebuilt pages are searched again, then clears it. A no-op replacement just moves on. Stitch/Document/Sidebar/FindPanel.swift: `FindState.next`.
- Test: BugScanM6Tests.testReplaceMovesPastTheTextItInserted red -> green (SidebarTests green)
- check.sh: PASS C1, PASS C2 (252 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake: lists Fix H1/H2/H4/H6/M1/M3/M4/M5/M7 and Verify H5 as missing; they're all in git log), PASS C5 (12 graded PASS), FAIL C6 (other bugs still open, expected)
- Next: M6 needs grading. Typing a new query clears `next` (runFind reads and clears it every time). Next open bug: M8.

## RED M8
Test: BugScanM8Tests (real LibreOffice runs through OfficeConverter.convert). A task cancelled before an Excel or Word conversion still runs LibreOffice to the end and returns the PDF; Cancel during the Excel fit-to-width macro falls through to the plain conversion and returns the PDF; two Word conversions at once: the first fails (shared profile):
```
BugScanM8Tests.swift:78: error: -[StitchTests.BugScanM8Tests testCancelDuringExcelMacroStopsTheConversion] : XCTAssertEqual failed: ("converted Book.pdf") is not equal to ("cancelled") - Cancel during the macro run fell through to a second conversion
BugScanM8Tests.swift:63: error: -[StitchTests.BugScanM8Tests testCancelledExcelConversionDoesNotRun] : XCTAssertEqual failed: ("converted Book.pdf") is not equal to ("cancelled") - a cancelled Excel conversion still ran LibreOffice to the end
BugScanM8Tests.swift:94: error: -[StitchTests.BugScanM8Tests testCancelledWordConversionIsACancellation] : XCTAssertEqual failed: ("converted Essay.pdf") is not equal to ("cancelled")
BugScanM8Tests.swift:105: error: -[StitchTests.BugScanM8Tests testTwoConversionsAtOnceBothSucceed] : XCTAssertEqual failed: ("["failed: LibreOffice couldn't convert First.rtf.", "converted Second.pdf"]") is not equal to ("["converted First.pdf", "converted Second.pdf"]")
** TEST FAILED **
```

## Pass: M8 fixed
- Changed: Stitch/Engine/OfficeConverter.swift: `convert` holds `OfficeGate` (a small actor lock, waiting tasks can be cancelled) around the whole conversion, so two runs never share the profile at once; the profile write, macro install and both runs happen inside it. `run` checks cancellation before launching, re-checks right after `process.run()` (Cancel that arrived before the launch had nothing to stop), and a run terminated by Cancel throws `CancellationError` (ProcessBox keeps a locked `cancelled` flag). `convert` checks cancellation after the macro run and after the plain run, so Cancel never falls through to the `--convert-to` fallback. Pipeline.prepare already rethrows CancellationError, so Word/PowerPoint cancels are no longer reported as "LibreOffice couldn't convert it".
- Test: BugScanM8Tests (4 tests) red -> green; Office tests in EngineTests/CSVConverterTests green
- check.sh: PASS C1, PASS C2 (256 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake: lists Fix H1/H2/H4/H6/M1/M3/M4/M5/M6/M7 and Verify H5 as missing; they're all in git log), PASS C5 (13 graded PASS), FAIL C6 (other bugs still open, expected)
- Next: M8 needs grading. Chose serialising over a profile per run, so LibreOffice's first-run profile setup still happens once. Next open bug: M9.

## RED M9
Test: BugScanM9Tests (the `FindReplace.replace`/`replaceAll` calls `replaceCurrent` and `replaceAll` make on a block's text). A match that starts or ends inside a ligature replaces the whole ligature, and a second match inside the same ligature is dropped:
```
BugScanM9Tests.swift:19: error: -[StitchTests.BugScanM9Tests testMatchEndingInsideALigatureKeepsItsLastLetters] : XCTAssertEqual failed: ("Optional("force")") is not equal to ("Optional("forfice")")
BugScanM9Tests.swift:21: error: -[StitchTests.BugScanM9Tests testMatchEndingInsideALigatureKeepsItsLastLetters] : XCTAssertEqual failed: ("force") is not equal to ("forfice")
BugScanM9Tests.swift:11: error: -[StitchTests.BugScanM9Tests testMatchStartingInsideALigatureKeepsItsFirstLetters] : XCTAssertEqual failed: ("Optional("ash market")") is not equal to ("Optional("fash market")")
BugScanM9Tests.swift:13: error: -[StitchTests.BugScanM9Tests testMatchStartingInsideALigatureKeepsItsFirstLetters] : XCTAssertEqual failed: ("ash market") is not equal to ("fash market")
BugScanM9Tests.swift:28: error: -[StitchTests.BugScanM9Tests testTwoMatchesInsideOneLigatureBothReplaced] : XCTAssertEqual failed: ("eport") is not equal to ("epport")
BugScanM9Tests.swift:29: error: -[StitchTests.BugScanM9Tests testTwoMatchesInsideOneLigatureBothReplaced] : XCTAssertEqual failed: ("1") is not equal to ("2")
** TEST FAILED **
```
(testWholeLigatureStillReplaced passes.)

## Pass: M9 fixed
- Changed: Stitch/Engine/FindReplace.swift: matches are found and replaced in the expanded text (ligatures spelled out). `rebuild` keeps every untouched character as written; a ligature a match only partly covers is spelled out with the uncovered letters on either side of the replacement ("ﬁsh", ish → ash gives "fash"; "oﬃce", of → for gives "forfice"), and two matches inside one ligature both count and are both replaced. New `replacing(...)` also returns where the replacement landed. Stitch/Document/Sidebar/DocumentWindowController+Sidebar.swift: `replaceCurrent` uses that range for the M6 "next match after the inserted text" count, so letters a ligature leaves before the replacement are counted.
- Test: BugScanM9Tests (3 of 4 red) -> green; SidebarTests and BugScanM6Tests green
- check.sh: PASS C1, PASS C2 (260 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake: lists Fix H1/H2/H4/H6/M1/M3/M4/M5/M6/M7/M8 and Verify H5 as missing; they're all in git log), PASS C5 (14 graded PASS), FAIL C6 (other bugs still open, expected)
- Next: M9 needs grading. `matches` still returns ranges in original characters (a partial-ligature match covers the whole ligature), so Find's result counting per block is unchanged except that a second match in one ligature now counts. Next open bug: M10.

## RED M10
Test: BugScanM10Tests (`AutoFill.plan`, the call Fill My Info makes). A field whose name says it's someone else's (guardian, emergency, parent, spouse) or not a person's name (SchoolName) falls through to its generic tooltip and gets your details:
```
BugScanM10Tests.swift:35: error: -[StitchTests.BugScanM10Tests testExcludedNameIsNotFilledFromItsTooltip] : XCTAssertEqual failed: ("["Alex Kim"]") is not equal to ("[]")
BugScanM10Tests.swift:29: error: -[StitchTests.BugScanM10Tests testSomeoneElsesFieldIsNotFilledFromItsTooltip] : XCTAssertEqual failed: ("["Guardian_Phone[0]", "EmergencyContact[0]", "Parent_Email[0]", "SpouseName[0]"]") is not equal to ("[]") - filled someone else's field: ["Guardian_Phone[0] = 555-0100", "EmergencyContact[0] = 555-0100", "Parent_Email[0] = alex@example.com", "SpouseName[0] = Alex Kim"]
** TEST FAILED **
```
(testTooltipStillFillsAFieldWithAMeaninglessName and testSomeoneElsesTooltipStillKeepsItEmpty pass.)

## Pass: M10 fixed
- Changed: Stitch/Engine/AutoFill.swift: new `Verdict` (`.item`, `.excluded`, `.noMatch`) and `verdict(_:)` (the old `match` body; someone-else names, passport/licence "about the document" names and not-a-person names return `.excluded`); `match` is now `verdict(...).item`, so its callers and SignEditTests are unchanged. `plan` consults the tooltip only when the name's verdict is `.noMatch`.
- Test: BugScanM10Tests (2 of 4 red) -> green; SidebarTests green
- check.sh: PASS C1, PASS C2 (264 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake: lists Fix H1/H2/H4/H6/M1/M3-M9 and Verify H5 as missing; they're all in git log), PASS C5 (15 graded PASS), FAIL C6 (M11-M14 still open, expected)
- Next: M10 needs grading. Next open bug: M11.

## RED M11
Test: BugScanM11Tests (a real `DocumentWindowController` opened on a 12-page PDF with a "Signature: ________" line on every page). `init` → `refreshTodo` reads every page's text with MuPDF on the main thread before returning, so all 12 pages' spots are already in To-Do when the window is built:
```
BugScanM11Tests.swift:52: error: -[StitchTests.BugScanM11Tests testOpeningDoesNotReadEveryPageOnTheMainThread] : XCTAssertLessThanOrEqual failed: ("12") is greater than ("1") - opening read 12 pages' text on the main thread: spots on [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
** TEST FAILED **
```

## Pass: M11 fixed
- Changed: Stitch/Document/EditSession.swift: `readTextInBackground(maxPages:done:)` opens its own `MuPDFDocument` on the original in a detached task (cancelled by `close()`), reads every source page's chars and lays out both the editable and readable blocks, then fills `blocksCache`/`readableBlocksCache` on the main actor and calls `done`; `readableBlocksIfRead(onPage:)` returns cached text only (nil before the read reaches a page; after it finishes, misses read on demand as before). Stitch/Document/Sidebar/DocumentWindowController+Sidebar.swift: `refreshTodo` reads only the page on screen synchronously, other pages come from the cache; `startReadingText()` starts the read and refreshes To-Do when it's done, moving to the To-Do panel if the window opened on Pages and spots turned up. Stitch/Document/DocumentWindowController.swift: `init` calls `startReadingText()`. Edit Text hover now finds the pages already cached once the read is done.
- Test: BugScanM11Tests.testOpeningDoesNotReadEveryPageOnTheMainThread red -> green (BugScanM5Tests, SidebarTests green)
- check.sh: PASS C1, PASS C2 (265 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake), PASS C5 (16 graded PASS), FAIL C6 (M12-M14 still open, expected)
- Next: M11 needs grading. The original's text never changes (caches are keyed by source page), so one read per session is enough; a rename during the read doesn't matter (the file is opened at the start). Next open bug: M12.

## RED M12
Test: BugScanM12Tests (a real `AppModel`: two PDFs → Merge → Arrange; the save folder is deleted, then Merge fails back to Arrange with `banner = .error`. The screen is drawn off-screen and read with Vision; a probe checks the screen's own text is read). Arrange and Done never draw the banner:
```
BugScanM12Tests.swift:114: error: -[StitchTests.BugScanM12Tests testDoneShowsAnErrorBanner] : XCTAssertTrue failed - Done doesn't show the error; it shows: mergedfilespageskbsearchablelecturepdfsaveddragmeintoachatstartoverrevealinfinder
BugScanM12Tests.swift:100: error: -[StitchTests.BugScanM12Tests testFailedMergeFromArrangeShowsTheError] : XCTAssertTrue failed - Arrange doesn't show why the merge failed ("“outlined-….pdf” couldn’t be moved to “Saved” because either the former doesn’t exist, or the folder containing the latter doesn’t exist."); it shows: arrangepagespagesjsortedbylecturenumberuseorderaddeddragtoreorderhoverapageandclickxtodropitfilenamelecturepdfsavetosavedvpagessavedcancelsavetomerge
** TEST FAILED **
```

## Pass: M12 fixed
- Changed: Stitch/Views/ArrangeView.swift and Stitch/Views/ResultViews.swift (DoneView): draw `BannerView` when `model.banner` is an error (a failed Merge comes back to Arrange, a failed Split into Parts to Done); the LibreOffice notice stays Home-only (Arrange already says "Left out … needs LibreOffice"). Stitch/App/AppModel.swift: `fail` posts a notification ("Stitch couldn't finish" + the message) when the panel isn't open, the way `finish` does on success.
- Test: BugScanM12Tests (2 tests) red -> green
- check.sh: PASS C1, PASS C2 (267 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake: lists Fix H1…M11 and Verify H5 as missing; they're all in git log), PASS C5 (17 graded PASS), FAIL C6 (M12-M14 open before this commit, expected)
- Next: M12 needs grading. The notification path isn't covered by the test (Notifier has no seam and the repro could only use existing API). The test reads the drawn screen with Vision on a white background (hosted SwiftUI exposes no accessibility tree here). Next open bug: M13.

## RED M13
Test: BugScanM13Tests (the real `OutputNameBlock` hosted in a window with its `FileNameField` focused, the way adding files focuses it; a real `AppModel`). A name the model changes while the field is mid-edit never reaches it, and typing sends the stale text back:
```
BugScanM13Tests.swift:86: error: -[StitchTests.BugScanM13Tests testANameChosenElsewhereReachesTheFieldAndSurvivesTyping] : XCTAssertEqual failed: ("Lecture 1–2.pdf") is not equal to ("Final.pdf") - the field still shows the old name after Save to…
BugScanM13Tests.swift:90: error: -[StitchTests.BugScanM13Tests testANameChosenElsewhereReachesTheFieldAndSurvivesTyping] : XCTAssertTrue failed - typing one letter undid the Save to… name: Stitch will save as "Lecture 1–2.pdfx"
BugScanM13Tests.swift:72: error: -[StitchTests.BugScanM13Tests testDroppingMoreFilesUpdatesTheFocusedField] : XCTAssertEqual failed: ("Lecture 1–2.pdf") is not equal to ("Lecture 1–3.pdf") - the field shows "Lecture 1–2.pdf" while Stitch will save as "Lecture 1–3.pdf"
** TEST FAILED **
```

## Pass: M13 fixed
- Changed: Stitch/Views/AppKitBridges.swift (`FileNameField`): the coordinator remembers the last text it sent up (`lastSent`). When the model's name differs from what the field shows and the field is mid-edit, a name that isn't the one this field just sent goes into the field editor, keeping the selection (clamped to the new length). Not editing: unchanged (`stringValue` is set).
- Test: BugScanM13Tests (2 tests) red -> green
- check.sh: PASS C1, PASS C2 (269 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake: lists Fix H1…M12 and Verify H5 as missing; they're all in git log), PASS C5 (18 graded PASS), FAIL C6 (M13 M14 open before this commit, expected)
- Next: M13 needs grading. Next open bug: M14.

## RED M14
Test: BugScanM14Tests (a real `AppModel`: a good PDF and an unreadable "Lecture 2.pdf" → Merge leaves it out → Back → the file is fixed in place, standing in for installing LibreOffice → Merge again). The retry prepares it and puts its pages in the grid, but `startMerge` only merges into `skipped`, so Arrange, Done and Home still say it's left out:
```
BugScanM14Tests.swift:60: error: -[StitchTests.BugScanM14Tests testAFileConvertedOnARetryIsNoLongerLeftOut] : XCTAssertNil failed: "Lecture 2.pdf (couldn't be read)" - the file is in the grid but still marked left out: Lecture 2.pdf (couldn't be read)
BugScanM14Tests.swift:63: error: -[StitchTests.BugScanM14Tests testAFileConvertedOnARetryIsNoLongerLeftOut] : XCTAssertEqual failed: ("["Lecture 2.pdf (couldn't be read)"]") is not equal to ("[]") - Arrange still says Left out: ["Lecture 2.pdf (couldn't be read)"]
BugScanM14Tests.swift:68: error: -[StitchTests.BugScanM14Tests testAFileConvertedOnARetryIsNoLongerLeftOut] : XCTAssertEqual failed: ("["Lecture 2.pdf (couldn't be read)"]") is not equal to ("[]") - Done says Left out: ["Lecture 2.pdf (couldn't be read)"] though the file was merged
** TEST FAILED **
```

## Pass: M14 fixed
- Changed: Stitch/App/AppModel.swift (`startMerge`'s done): after merging the prepare result, every file it prepared is removed from `skipped`, so a file left out last time (no LibreOffice, unreadable) and converted on the retry no longer shows as "Left out" on Arrange, Done (the merge's `skipped` names) or its Home row. A file that fails again still gets its new reason.
- Test: BugScanM14Tests.testAFileConvertedOnARetryIsNoLongerLeftOut red -> green
- check.sh: PASS C1, PASS C2 (270 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), FAIL C4 (the known grep -q/pipefail flake: lists Fix H1…M13 and Verify H5 as missing; they're all in git log), PASS C5 (19 graded PASS), FAIL C6 (M14 open before this commit; M2 and M15 blocked on Liam)
- Next: M14 needs grading. After that, no bug is open or verify; only M2 and M15 remain, blocked on product decisions.

## RED M15
Test: BugScanM15Tests (a real `AppModel`: Lecture 1–3 → Merge → Arrange; Lecture 2's second page removed and Lecture 3 dragged to the front through `removeTile` and the tile drag/drop; Back; then Merge again with the same files, with Lecture 4 added, or with Lecture 1 removed). `showArrange()` always rebuilds with `keepingRemovals: false`, so the removed page comes back and the order resets:
```
BugScanM15Tests.swift:90: error: -[StitchTests.BugScanM15Tests testAFileAddedOnHomeGoesAtTheEnd] : XCTAssertEqual failed: ("["Lecture 1 p1", "Lecture 2 p1", "Lecture 2 p2", "Lecture 3 p1", "Lecture 4 p1"]") is not equal to ("["Lecture 3 p1", "Lecture 1 p1", "Lecture 2 p1", "Lecture 4 p1"]") - adding a file threw away the removed page and the custom order
BugScanM15Tests.swift:103: error: -[StitchTests.BugScanM15Tests testAFileRemovedOnHomeKeepsTheRest] : XCTAssertEqual failed: ("["Lecture 2 p1", "Lecture 2 p2", "Lecture 3 p1"]") is not equal to ("["Lecture 3 p1", "Lecture 2 p1"]") - removing a file threw away the other files' removed page and order
BugScanM15Tests.swift:76: error: -[StitchTests.BugScanM15Tests testBackAndMergeAgainKeepsTheArrangement] : XCTAssertEqual failed: ("["Lecture 1 p1", "Lecture 2 p1", "Lecture 2 p2", "Lecture 3 p1"]") is not equal to ("["Lecture 3 p1", "Lecture 1 p1", "Lecture 2 p1"]") - Back and Merge again threw away the removed page and the custom order
** TEST FAILED **
```

## Pass: M15 fixed
- Changed: Stitch/Model/Arrangement.swift: `keeping(files:builtFrom:)` carries an arrangement over to the current prepared files: items of files still there with the same page count keep their place (so removed pages stay removed and the custom order stays), files gone or with a changed page count leave, files it wasn't built for are appended in default layout (expanded when the whole grid is ≤ 16 pages). Stitch/App/AppModel.swift: `showArrange()` uses it instead of rebuilding from scratch, and `arrangedFiles` remembers which files (and page counts) the grid was built for (reset by Start Over); the order-mode rebuild on Arrange still keeps removals and takes the new mode's order.
- Test: BugScanM15Tests (3 tests) red -> green (BugScanM14Tests green)
- check.sh: PASS C1, PASS C2 (273 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), PASS C4, PASS C5 (20 graded PASS), FAIL C6 (M15 open before this commit; M2 blocked on Liam)
- Next: M15 needs grading. Changing the order mode on Home with the same files keeps the Arrange grid as it was (Liam: same files keep the arrangement as it is). After grading, only M2 remains, blocked on a product decision.

## Pass: M15 regrade fix
- Changed: Stitch/App/AppModel.swift: the grader found the Home order switch ("Use order added" / "Sort by…") no longer reached the grid after Back (`setOrderMode` only rebuilds on Arrange, and `showArrange()` kept the old layout). `arrangedOrder` remembers the mode the grid was laid out in; if Merge again finds a different mode, the grid is rebuilt in the new mode's order without the removed pages, as switching on Arrange does; same mode keeps the grid as before. The removals rebuild now only counts pages missing from files the grid was built for (same page count), so a file added on Home comes in whole instead of with every page "removed". Start Over resets `arrangedOrder`.
- Test: BugScanM15Tests (3) and BugScanM14Tests still green. A throwaway test (not committed; a Fix commit can't touch StitchTests) passed: Lecture 2 + Lecture 1 (2 pages) → remove Lecture 1 p2 → Back → order added → Merge gives [Lecture 2 p1, Lecture 1 p1]; Back and Merge with no switch keeps it; switching back to smart gives [Lecture 1 p1, Lecture 2 p1].
- check.sh: PASS C1, PASS C2 (273 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), PASS C4, FAIL C5 (M15 graded FAIL 5 before this commit), PASS C6 (M2 blocked)
- Next: M15 needs regrading. Switching the order and back again before Merge keeps the custom order (the mode matches what the grid was laid out in). Only M2 remains, blocked on Liam.

## RED M2
Re-added BugScanM2Tests (from the "Pass: M2 blocked" entry) after the locked PageActionTests were changed to delete the snapshot too. Same failures as before:
```
BugScanM2Tests.swift:56: error: -[StitchTests.BugScanM2Tests testSaveAndRebuildStillWorkAfterTheOriginalIsDeleted] : XCTAssertNil failed: "cannot open …/Lease.pdf: No such file or directory" - the rebuild failed once the original was gone
BugScanM2Tests.swift:57: error: -[StitchTests.BugScanM2Tests testSaveAndRebuildStillWorkAfterTheOriginalIsDeleted] : XCTAssertTrue failed - the viewer never got the edit: ["Lease page 1", "Lease page 2", "Lease page 3"]
BugScanM2Tests.swift:61: error: -[StitchTests.BugScanM2Tests testSaveAndRebuildStillWorkAfterTheOriginalIsDeleted] : XCTAssertNoThrow failed: threw error "mupdf("cannot open …/Lease.pdf: No such file or directory")" - Save Copy failed once the original was gone
BugScanM2Tests.swift:63: error: -[StitchTests.BugScanM2Tests testSaveAndRebuildStillWorkAfterTheOriginalIsDeleted] : XCTUnwrap failed: expected non-nil value of type "URL"
BugScanM2Tests.swift:84: error: -[StitchTests.BugScanM2Tests testSaveAppliesEditsToWhatWasOpenedNotToAReplacedOriginal] : failed: caught error: "mupdf("invalid page number: 2")"
** TEST FAILED **
```

## Pass: M2 fixed
- Changed: Stitch/Document/EditSession.swift: `snapshot` (`working-0.pdf`, the byte copy made at open) is what the rebuild, `saveRequest` (so Save Copy, the quit review's saves and Extract), the layout document (init now opens the copy, not the original, and removes the work folder if that fails) and `readTextInBackground` read; the old working copy is deleted unless it's the snapshot. `original` only names copies and picks their folder. Stitch/Engine/SaveCopy.swift: `Request.source` (nil reads `original`, so other callers are unchanged); `render` reads it.
- Test: BugScanM2Tests (2 tests) red -> green; PageActionTests (32, including the three amended ones that now delete the snapshot) green
- check.sh: PASS C1, PASS C2 (275 tests, 0 failures), PASS C3 (24 PASS, 0 FAIL), PASS C4, PASS C5 (21 graded PASS), FAIL C6 (M2 open before this commit)
- Next: M2 needs grading. Left as is on purpose: CombinePanel's `combineCurrentFile` still adds `session.original` when nothing was saved. It's a merge input chosen by name (the merged file is named after it), not a rebuild or save; if the original is gone the merge reports it as unreadable. After grading, no bug is open.
