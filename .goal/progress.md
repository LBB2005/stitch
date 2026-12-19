# Loop 1 progress

Each pass appends one entry. RED blocks hold the failing output of a repro test before its fix.


## Pass: H3 verified
- Changed: StitchTests/BugScan/BugScanH3Tests.swift (new): merges two PDFs through Pipeline.prepare + Pipeline.merge (shrink off) and reads the output back with CoreGraphics (/Outlines present) and PDFKit (labels Alpha, Beta; targets pages 0 and 2).
- Test: BugScanH3Tests.testMergedPDFHasOneBookmarkPerFileAtItsFirstPage passed, already fixed by 464dc38 (PDFTools.save swaps two pages and back before writing so PDFKit keeps the new outline).
- check.sh: not run (verify pass, no app code changed).
- Next: H7 is the next verify line, then H1.
