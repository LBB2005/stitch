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
