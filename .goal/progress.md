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
