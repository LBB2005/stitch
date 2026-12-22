# Loop 1 bug status

One line per bug: `<ID> <status> <note>`. Statuses: open, verify, fixed, already-fixed, blocked.
The loop is done when no line says open or verify.

H1 fixed Save records the change count, form values and History position when the request is built; closing re-checks after its save
H2 fixed Shrink and OCR flatten non-link annotations (MuPDF bake into a work copy) before redrawing; OCR only uses it for the pages it replaces
H3 already-fixed (fixed by 464dc38) Merged PDFs keep one bookmark per file; PDFTools.save swaps two pages and back so PDFKit writes the outline
H4 fixed Stamps get a fresh file name per render; a superseded rebuild cancels its detached work and deletes its working copy
H5 already-fixed (fixed by bb529c6) EditSession keeps pendingPages across rebuilds; the winning rebuild swaps every page changed since the last copy, a failed one keeps them
H6 fixed Each job has an id; a cancelled or replaced job's progress and completion are ignored. Pipeline checks cancellation before every move and JPEG write and deletes what a cancelled job saved
H7 already-fixed (fixed by 8691421) SaveCopy.sameFile resolves symlinks; a session opened through a link refuses Save Copy As onto the real file
M1 fixed MergeJob gives each run an id; progress and completion from a cancelled or replaced run are ignored, and a success that arrives after Cancel deletes what it saved (Pipeline.discard) instead of opening it
M2 open Liam approved changing the 3 locked PageActionTests: they now delete the original and working-0.pdf, so they still fail rebuilds once rebuilds and saves read the snapshot. Re-add BugScanM2Tests from the progress.md "Pass: M2 blocked" entry as a new Repro M2 commit, then fix (rebuild, save and layout read the snapshot; check Combine's combineCurrentFile too)
M3 fixed StampRenderer runs every edit's text removal before placing any stamp, so a later removal can't filter an earlier stamp
M4 fixed Invisible characters (alpha 0, like the OCR layer) are left out of editable blocks and movable text runs; To-Do still reads them
M5 fixed TodoFinder finds spots in the page's upright frame (PDFKit rotation, plan turns included) and maps them back to user space
M6 fixed Replace sets the next result to the first match after the inserted text; the rebuild's Find refresh selects it
M7 fixed Shrink maps link rects and targets through the page's redraw transform: links on rotated pages kept, crop origin applied to targets
M8 fixed LibreOffice runs one at a time (OfficeGate); a cancelled task never launches soffice, a run ended by Cancel throws CancellationError, and Cancel during the Excel macro no longer falls through to a second run
M9 fixed Matching runs on the expanded letters; a ligature a match only partly covers keeps its other letters around the replacement, and two matches in one ligature are both replaced
M10 fixed AutoFill.verdict says matched, excluded or no match; Fill My Info only reads the tooltip when the name says nothing either way
M11 fixed Opening reads the pages' text in the background with its own MuPDFDocument and refreshes To-Do when it arrives; only the page on screen is read on the main thread
M12 fixed Arrange and Done draw the error banner a failed Merge or Split comes back with; a failure with the panel closed posts a notification
M13 fixed The focused filename field takes a name the model changed on its own (more files, Save to…) into its field editor; what it just sent up is left alone
M14 fixed After a retry prepares a file, its old "Left out" entry is cleared, so Arrange, Done and Home stop listing it
M15 fixed Merge again after Back keeps the grid: same files, as it was left; files added or removed, the others keep their removals and order and new files go at the end; an order switched on Home since reorders it (removals kept)
