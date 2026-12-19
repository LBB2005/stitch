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
