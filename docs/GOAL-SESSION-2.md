# Goal session 2: UI bugs, back-end bugs, AI analysis

Liam's goal (2026-12-22): about 7 hours of work on Stitch. 2 hours on UI bugs found by using the app, 2 hours on
back-end bugs, then 3 hours on an AI analysis feature that runs the `claude` CLI already on the Mac.

## Clock
- Start: 2026-12-22 19:47:24 EST (epoch 1797986844). Check with `echo $(( ($(date +%s) - 1797986844) / 60 )) min`.
- Phase 1, UI bugs: 0:00–2:00 (until about 21:47).
- Phase 2, back-end bugs: 2:00–4:00 (until about 23:47).
- Phase 3, AI analysis: 4:00–7:00 (until about 02:47 on 2026-12-23).
- A phase that runs out of bugs early moves on to the next; the 7-hour total still holds.
- As it went (see Result): Phase 1 0:00–1:49, Phase 2 1:49–3:55, Phase 3 3:55–7:00, in working time. The Mac
  slept 01:14:09–11:25:45 on 2026-12-23 (pmset log), so 7:00 fell at about 12:59 that day, not 02:47.

## Rules for this session
- Branch `goal/session-2`, off `sign-and-edit` (e41834c). One commit per fix. Nothing pushed or merged.
- Every fix gets a test where a unit test can show it, in a new file under `StitchTests/` (the loop-1 guard still
  blocks edits to tests that existed before loop 1, and that's a fair rule here too: don't weaken old tests).
- `scripts/test.sh CODE_SIGN_IDENTITY=-` stays green at the end of each phase (275 tests at the start).
- CLAUDE.md rules hold: originals never written, MuPDF only in the C shim inside `fz_try`, Swift 6 strict
  concurrency, system colors and SF Symbols, light and dark.
- Clicking around uses the Debug build with its own settings, never the installed app's Recent list or Keychain.
- AI analysis: Stitch itself still makes no network calls. It runs the person's own `claude` CLI only when they
  ask for an analysis, shows what it will send, and works without it installed (the feature just says how to get it).

## Backlog
Low bugs from `docs/audits/BUG-SCAN.md` (L1–L25), plus anything found by using the app.
- UI: L2, L3, L4, L6, L9, L10, L11, L12, L17, L19, L20, L21, L22.
- Back end: L1, L5, L7, L8, L13, L14, L15, L16, L18, L23, L24, L25, the two "not proven" suspicions.

## Log
(newest last; each line: time since start, what, commit. Times are the commit times against the start; the
first labels I wrote ran ahead of the clock and were corrected at 1:37.)
- 1:05 Debug build gets its own bundle ID, settings and Keychain entries (L24). Before that change was built, my
  first Debug run saved a test signature and details ("Sam Tester") into the installed app's Keychain service;
  both entries were new (created = modified, 20:45 today), and I deleted them, so the installed app is as it was. 2fe578c
- 1:05 Signing fixes from clicking around: To-Do Sign / Initial All / page click with no signature now finish the
  placement after the pad; signatures fit short blanks; To-Do labels use the last clause; pad note wraps. 1e85532
- 1:13 Debug runs start with empty test Keychain entries: each rebuild is signed afresh, so reading an entry an
  earlier build saved put a Keychain prompt on screen (it did, after the 1:05 rebuild). Deleting never asks.
- 1:13 L2: "Edited" follows History's position (the last applied entry vs. the saved one), so undoing back to
  the original or the saved copy clears it; seen in the app via History → Opened the original. Red: 2 of 4 failed.
- 1:15 L6: a text box clicked on a page turned 90°/270° opens with the click a quarter of the way down (its first
  line), not three quarters. Red: 0.75 on 90° and 270°; 0° passed. Also History's badge reads "No changes" (not
  "Saved") for a PDF that was never saved and has nothing applied.
- 1:17 L12 is the form-thumbnail fix (f3492f0). L4: ⌘K keeps the highlighted row when results update for the
  same query, and a waiting Spotlight search is cancelled on stop. Red: highlight jumped "tab" → "settings".
- 1:18 L19 (was SUSPECTED, now proven): a second Merge/Split click during the slide made Working the return
  screen, so Cancel stayed on Working. A job can't start while one is running. Red: "working" ≠ "arrange".
- 1:18 L11: Combine says, on the panel, when "Add this PDF" would leave out unsaved changes (also after an
  earlier save, which added the older copy silently). Red: the note didn't exist.
- 1:19 L10: the chosen address is kept in range in one place (`Profile.filledAddress(at:)`) for the pills and
  Fill My Info; a blank address never stands in for "the first"; My Info redoes its field matches when your
  details change. Red: old `value(.street)` with a blank first address gave "". (test.sh now also shows
  "Executed 1 test" lines.)
- 1:21 L9: Keychain problems are kept per account; placing a signature or initials only stops for its own.
  Red: with unreadable details, ⌥⌘I/place(.initials) showed the details' error and no pad.
- 1:22 L21: drops that add nothing say why (a folder with nothing usable, files already in the list), and a
  drop during a job is refused (files slide back) with a note on the Working screen. Red: 3 of 3 had no message.
- 1:23 L22: Open at login waiting for approval shows On with a note (it used to flip to Off next time), and a
  failure says the real reason unless Stitch isn't in Applications. Settings and setup share `LoginItem.change`.
  Red: the state/note/message functions didn't exist (the old code had no such cases).
- 1:23 L20 (SUSPECTED; fixed by reading, not reproduced: one display here): the panel's height limit now comes
  from the icon's screen, like its top. Test pins the frame math.
- 1:24 L17: History quotes a change inside a word as that word on both sides ("hours" → "hour" reads Changed,
  not Removed). Red: 3 wrong summaries; the existing summary tests still pass.
- 1:25 L3: Recent keeps each file's bookmark and resolves it again (renamed/moved files stay; stale bookmarks
  are remade; never mounts a disk to look). Red: the renamed file dropped out, also after relaunch.
  UI backlog done: L2 L3 L4 L6 L9 L10 L11 L12 L17 L19 L20 L21 L22.
- 1:32 Ran `-StitchDemo app-flow` (24 PASS, 0 FAIL) and `welcome-flow` (10 PASS, 0 FAIL). Full suite: 308 tests,
  0 failures. Found in the app: VoiceOver read the toolbar icons by symbol name ("Left and right arrows" for Fit
  Width); they now carry their labels. Red: no descriptions.
- 1:34 Found with Find → Replace All ("tenant" → "renter") on Report.pdf, for Phase 2:
  F1. "Replaced 5 matches", but page 3 (turned 90°) still says "tenant" in its original font.
  F2. Each edited page is redrawn in Times, though the text was a sans font, untouched lines included.
  F3. The edited block's lines come out evenly spaced: the gap between paragraphs is gone (the line-pitch
      suspicion in TextLayout, now seen).
- 1:36 Found in the app: Combine's row for this tab's own file now says "without unsaved changes" (the note by
  "Add" vanished once the file was in the list). And Find: typing past a match ("Outlook" → "Outlook ") said
  "No matches" but left the old match selected on the page; now cleared (a person's own selection is kept).
  Red: the selection stayed.
- 1:39 Found in the app: a To-Do row's Sign/Date button only shows on hover, so VoiceOver couldn't fill a spot.
  Rows now have the fill as a VoiceOver action and a right-click menu (Sign/Date, Show on Page). Checked by
  build only: SwiftUI builds its accessibility tree only for a running assistive app, so neither a unit test
  nor the background tools can read it, and a background right-click isn't allowed. Liam can try a right-click.
- 1:40 Found in the app: Settings → Your Info's Save button sat over the scrolling form with nothing behind
  it, so the form's text ran under it. It has its own bar now (divider + bar material), like Pages' action
  bar. Checked with `scripts/winshot.sh appsettings-yourinfo` light and dark (layout only; no unit test).
- 1:44 Found in the app: Delete in Settings → Signatures removed a signature at once (Touch ID alone doesn't ask
  again within 5 minutes), and so did the Sign panel's right-click Delete. Both now ask "Delete this
  signature? It can't be brought back…". Seen in the app: Cancel keeps it, Delete removes it. Red: the Sign
  panel's Delete showed no question.
- 1:45 Found in the app: two recent "Lease.pdf"s from different folders showed as identical "Lease" cards on
  the start window; same names now add the folder ("Lease · samples", "Lease · Pages"), seen in the app.
  Red: the names function didn't exist (the old card always showed the bare name).
- 1:46 Full suite: 316 tests, 0 failures. Read for Phase 2: F1 is text that runs sideways on screen (page 3 has
  /Rotate 90 over upright text): `TextLine` assumes horizontal lines, so the removal band covers one letter
  and the new text is laid across a one-line column. F2: the font is `.SFNS-Regular` (the system font), not
  found by name, and MuPDF marks fonts serif unless the font's OS/2 table says sans, so it falls back to Times.
- 1:49 UI phase closed (full suite 316/0 at 1:46). F1 (first item worked after it, found by Replace All): text
  that runs sideways on screen is marked (`TextBlock.sideways`, from the letters' origins) and isn't edited
  in place: Edit Text says why, Replace says why, Replace All counts it ("…; 1 in sideways text left as it
  is"). Red: "Replaced 1 match" and a half edit on a /Rotate 90 page of upright text. In-app check blocked:
  background typing can't put letters into SwiftUI fields (only raw keys reach the binding).

## Phase 2: back end (1:49 →)

- 1:52 F2: text in the system font (`.SFNS-Regular`, what Pages, TextEdit and most Mac apps write) was redrawn
  in Times after an edit: CoreText gives Times New Roman for that name. `FontMatcher` maps SF names
  (.SFNS…, .SFUI…, SFPro…) to `.AppleSystemUIFont` (+Bold/Italic), which resolves to SF. Red end to end:
  an edited line saved as `AAAAAB+TimesNewRomanPSMT`; green: saved as SFNS. 34 related tests pass.
- 1:53 F3: an edited block holding a paragraph gap was redrawn at one average pitch (25 pt for lines 16.8 apart
  with a 33.2 gap), so every line moved. `lineHeight` is now the lower median of the gaps; each laid line
  keeps its own baseline (`Laid.baselines`), pushed down one line per wrapped line above it. Red: baselines
  25/25 apart; green: 16.8 then 33.2, and a wrapped line keeps the gap below it. 68 related tests pass.
- 1:55 L13: "Place of Birth", "City/Country of birth", "Birth Name", "Birth Certificate Number" got your date of
  birth (and were safe from city/country matching only by luck). They're now left out of Fill My Info. Red:
  9 names matched dateOfBirth; green, and DOB/Birthdate/Birthday still match. AutoFill + Sidebar + M10 pass.
- 1:55 L16: full-width (講義１…１０) and Arabic-Indic digits read as Int.max, so they weren't a series; runs over 18
  digits compared by their last 18. Numbers are now any-length values read with `wholeNumberValue`, compared by
  length then digits. Red: 3 of 4 failed; green, and SmartOrder/Arrangement tests (16) pass.
- 1:56 L15: a timed-out (or unstartable) Excel fit step threw straight out of `convert`, skipping the plain
  conversion. `OfficeConverter.attemptFit` now turns any failure but Cancel into "fall back". Red is by
  reading only (the old code had no seam to test; the new test wouldn't compile against it); 4 tests green.
- 1:58 L8: `SecItemDelete`'s status was thrown away, so Settings → Delete My Signature… said "Removed" even when the
  Keychain refused. Deletes now check it (`checkDelete`: not-found counts as removed); `deleteAll` tries every
  item, reads back what's left and returns the error, and Settings says "Not all of it was removed: …".
  Emptying a signature list throws instead of pretending. Red by reading (no seam); 4 new + 46 signing/storage
  tests pass, and a fresh store finds nothing after a delete.
- 1:59 L1: ⌘S then ⌘W asked "Save a copy of your changes?" while the copy was being written, and Don't Save tore
  the tab down under the save (deleting the work folder it reads). A close during a save now waits for it,
  then closes, or asks if something is still unsaved; Don't Save chosen during a save waits too. Red: the
  question sheet appeared mid-save and the tab stayed open; green in 0.3 s, copy written, tab closed.
- 2:01 L18: JPEG output was written straight to the name `uniqueURL` chose (ImageIO replaces a file), so two jobs
  at once could overwrite one output. JPEGs are now written aside, and every output (JPEG and PDF) goes in via
  `OutputNaming.moveIntoPlace`, whose move refuses to replace and moves on to "(2)". Red by reading (the race
  needs the new seam); 33 engine/pipeline tests pass, including a name taken after it looked free.
- 2:01 Suspicion "TextLayout pitch can be 0 or negative": closed by F3 (only gaps over half the font size count).
- 2:04 L23 (part 1): every menu bar run's merged/OCR'd/shrunk/bookmarked copies stayed in one work folder until
  Start Over or Quit. Merge and Convert to PDF now get a run folder each, removed when the run ends (or fails);
  an over-limit result keeps its folder until Split uses it or the next run starts. Red: three merges left three
  `merged-…` copies; green, and a model-level over-limit → Split test passes. 11 menu bar model tests pass.
- 2:05 L23 (part 2): Quit (menu bar icon's menu or ⌘Q) during a merge quit at once; only unsaved tabs were asked
  about. A running job (menu bar, start canvas or Combine panel) now asks "Stop the job that's still running
  and quit?" first. Red by reading (no check existed); 2 tests green (the question, and a start-canvas merge
  counts as running) plus OneWindowTests (7).
- 2:06 L25: after a rebuild that swapped in only the changed pages, the previous working copy was deleted while
  pages on screen still came from it. `ShownCopies` tracks which copy each shown page comes from; a copy goes
  only when none does (a whole swap lets every earlier one go; closing the tab removes the rest). Red: edit
  page 1, then page 3, and page 1's copy was gone; green, plus 3 tracker tests and the editing suites.
- 2:08 L7: `smu_page_chars` kept its result list in a local struct changed inside `fz_try` (undefined after the
  longjmp into `fz_catch`); `smu_page_objects` had the same pattern. Both lists now live on the heap behind a
  volatile pointer. By reading (an fz_throw mid-walk can't be forced from a test); a guard test pins the error
  path (failed reads throw, the document still reads) and 16 shim/move tests pass.
- 2:09 L5: MuPDF's redaction deletes links and FreeText comment boxes touching the area, so editing a paragraph
  with a hyperlink dropped the link (working copy and saved copy). For plain text removal the shim now copies
  /Annots first and puts back any Link, FreeText (and its Popup) that went; cover boxes still remove what's
  under them. Red end to end: the saved page had no link and no comment; green, plus 40 save/security tests.
- 2:13 L14: past ~150 columns a CSV's cells drew only their first character, and from ~45 columns numbers wrapped
  a digit or two per line. Text now shrinks (to 6 pt) before words break, columns are measured at the size
  they're drawn, and a table still too wide is drawn in bands of columns, each with its header and a
  "columns 1–21" footer. Red: 480 of 480 cells cut at 160 columns, 180 numbers broken at 60; green, plus the
  CSV and pipeline suites; checked a rendered 60-column page by eye.
- 2:14 Suspicion `resolveFieldName` (ambiguous short name): checked with a nested-field PDF. PDFKit reports full
  names ("Buyer.Name", "Seller.Name") and duplicated pages share one field, so the short-name fallback never
  meets two matches in practice. Closed, no change. The scan's list is now done; new reviewers started on the
  engine code it covered lightly.
- 2:17 New (found probing): a scanner's multi-page TIFF became only its first page, in merges, Convert to PDF
  and Convert to JPEG, and the file list said "1 page". Every page of a TIFF is used now (one JPEG per page,
  "Scan page 2.jpg"); GIFs and HEIC bursts still make one page. Ruling: frames count only for TIFF, since an
  animated GIF as 100 pages would be worse. Red: 1 page, 1 JPEG, count 1; green, plus 19 image/pipeline tests.
- 2:18 New: ⌘K dropped recent files and actions with accents unless the accent was typed ("resume" didn't
  find "Résumé.pdf"; Spotlight rows already matched). `CommandMatch` ignores accents and case now, ranked as
  before. Red: 4 of 5 new tests; green, plus the old ⌘K tests (12).
- 2:21 Full suite (mid-phase check, finished just before this line): 366 tests, 0 failures.
- 2:21 New: the font fallback treated any uninstalled font with "book" in its name as serif, so editing text
  set in Gotham-Book or Futura Book typed Times New Roman. "Book" is a weight name; dropped from the serif
  keywords ("antiqua" added for Book Antiqua). Red: Gotham-Book gave Times; green, plus the old font test and
  27 save/MuPDF tests.
- 2:23 New: opening a damaged file showed MuPDF's words ("no objects found", "invalid key in dict") under
  "Couldn't open …", and a PDF with no pages opened into an empty window. Now: "It may be damaged, or it isn't
  a PDF." (or "It isn't there any more." / "You don't have permission to read it."), and "It has no pages."
  Red: the raw strings and a 0-page session; green, plus 37 MuPDF/session/security/window tests.
- 2:26 New: images with unequal DPI (faxes, 204 × 98) came out at 77% size (a letter page as 470 × 610 pt) with
  a quarter of their pixels dropped: ImageIO's thumbnail squeezes them to square pixels within the stored
  size. Upright ones are now read as stored, and the page size comes from the stored pixels and each
  direction's DPI. Red: 470 × 610; green 610 × 792 with all 1728 × 1078 pixels, plus 17 image/pipeline tests.
- 2:27 New: a very thin image (600 × 1 px at 300 DPI) made a 0 × 0 page, which readers treat as no page. Pages
  are at least 1 pt each way now. Red: 0 × 0; green 144 × 1, plus the image tests.
- 2:32 Reviewer B (editing engine) reported 5 findings; fixing them in order of harm.
- 2:32 B1: Initial All stamped your initials into "Initial deposit: $___", "Initial term ___ months" and the
  landlord's box, and To-Do took "Signed this ___ day of" for a signature spot. "Initial" now counts only as the
  label ("Initials", "Tenant initials", "Initial here", "Please initial"), "Signed" only alone or as "Signed by",
  "Signature date" is a date, and Initial All skips boxes naming someone else (Fill My Info's list, now shared as
  `AutoFill.otherPeople`). Red: 7 failures; green, plus 42 To-Do/sidebar/signing tests.
- 2:34 B3: Fill My Info put your email into "Home Mailing Address" (joined, "home mailing" reads "…email…") and
  only your first name into "First and Last Name". Email now matches word by word; a field naming both first
  and last gets your full name, or is left alone when it asks for last name first ("Name (Last, First, MI)").
  Also "Bank Name" no longer gets your name, "Unit Price" isn't your apartment, and a one-box "City, State,
  ZIP" is left alone. Red: 12 failures; green, plus the old AutoFill, M10 and sidebar tests (42).
- 2:36 B4: the "new text now overlaps other content" warning checked the newest edit, not the one just
  changed, so lengthening an earlier paragraph over the next said nothing. It now checks every edit the change
  made or changed. Red on the old code (no warning); green, plus 20 editing tests.
- 2:37 B5: History named moved text with ligature letters dropped ("Moved “…the f rst day”"): MuPDF gives the
  second letter of "fi" no width, and the piece's text read it as a space. Zero-width letters now join the
  word. Red: "the f rst day of the f fth month"; green, plus 40 move/sidebar tests. Labels only; the PDF was fine.
- 2:40 B2: moving a piece took along part of a neighbouring text edit that had grown into it: every edit was
  stamped first, then each move lifted its region from that page. Now one step (`StampRenderer.apply(_:moves:)`,
  used by rebuilds and Save) takes out the old text, applies the moves to a page with no new text yet, then
  places each edit's new text, shifted with the move that took its block (left out if that piece was deleted).
  Red: Zulu moved down with 4 of Alpha's lines and 4 words were lost; green, plus move/edit/save tests (44).
- 2:40 Reviewer A (merge/shrink/OCR pipeline) reported 6 findings; reading them next.
- 2:44 A2: when Shrink couldn't fit, it offered its last (150 DPI) redraw even when that was bigger than the
  original: a black-and-white scan grows when redrawn as JPEG. The Done screen said "Still 134.7 MB with images
  at 150 DPI" for a 9.9 MB file, and Split cut the bloated copy. Now the ladder keeps its smallest step and stops
  once a step comes out no smaller than the source; the full-quality file is offered instead when it's smaller
  (`OverLimit.dpi` nil, the Done and Combine texts and Split's note say so); and a file under the real limit
  (Shrink aims for 98%) gets no warning. Red: 7 failures; green, plus PDFEngine/Pipeline/RunFolder (26).
- 2:46 A1: Shrink never downsampled images on turned pages (/Rotate 90/180/270, as Preview, Stitch's Pages
  panel and scanners set): it drew each page upright through its turn, and the Quartz filter leaves images under
  a turned transform at full resolution. Pages are now redrawn in their own unturned orientation and get their
  turn back; links move with the crop only. Red: 9.0 MB turned vs 1.4 MB upright, and the turns were lost;
  green, plus the old M7 (links on turned/cropped pages), H2 and engine tests (28).
  Ruling: a turned scan that OCR replaces stays upright with its image drawn turned, so Shrink still can't
  downsample it. Why: the old test `testOCROnRotatedScanIsUpright` pins OCR's output as an upright page, and old
  tests are off limits. Cost if wrong: a turned scan with OCR and Shrink both on stays big, as before.
- 2:50 A6: Convert to PDF with one PDF per image threw away each file's Shrink result: a file still over the
  upload limit was saved with plain success (no warning, no Split), and a shrunk file wasn't reported. Now the
  shrink is reported (summed, at the lowest DPI used), one file over the limit gets the Split offer under its own
  name, and several are named in the note. `OverLimit.saved` names the full-quality file, so Split's "copy kept
  as" note names the right one. Red: 3 failures (no over-limit, no note, no shrink); green, plus Pipeline,
  ShrinkBigger, RunFolder and AppModel tests (15).
  Ruling: several shrunk files are reported as one total at the lowest DPI used. Why: the Done screen has one
  shrink line. Cost if wrong: a file kept at 220 DPI is described as 150.
- 2:51 A5: OCR deleted every link on the pages it recognised: the replacement page was new and had no
  annotations, and only links *to* replaced pages were fixed. Links on a page now go onto its replacement,
  moved the way the page was redrawn; web links keep their address, links to pages are sent to the final page
  list. Red: the recognised page had no links; green, plus PDFEngine, Pipeline and H2 tests (24).
- 2:53 A3: "Make scans searchable" skipped scanned pages with a few characters of real text (a Bates number,
  "Page 1 of 3", a fax header) and the Done screen still said "searchable". A page now also needs OCR when an
  image covers at least half of it and its text is sparse for its size (under one character per 1,000 pt²);
  coverage is read with MuPDF only for such sparse pages. Recognised lines that overlap the page's own text are
  dropped, so the stamp isn't doubled. Red: 4 failures; green, plus OCR-links, PDFEngine, Pipeline and H2
  tests (27). A text page with a photo on half of it is still left alone (guard test).
- 2:55 A4: merging dropped each PDF's own bookmarks: one bookmark per file replaced them, and a single file
  (alone, or just shrunk or OCR'd) kept none. Each file's bookmarks now go to where their pages went in the
  merge, nested under that file's entry (or on their own for one file); a bookmark whose page was left out is
  dropped and its children move up. Red: no bookmarks in all 3 cases; green, plus PDFEngine, Pipeline and M7
  tests (25).
  Ruling: a kept bookmark points at the top of its page, not its exact spot. Why: Shrink and OCR redraw pages,
  which moves points; chapters start at a page top. Cost if wrong: a mid-page bookmark lands a little higher.
- 2:56 B-suspected, now confirmed: Replace All on a duplicated page said "Replaced 6 matches" for 3, because
  its de-dup key used the display page. Keyed by the original's page now. Red: "Replaced 6 matches"; green,
  plus sidebar and sideways-text tests (32).
- 2:58 A-suspected, now confirmed: a Convert to JPEG or one-PDF-per-image job that failed on one file (not
  cancelled) threw, and left the files it had already saved unreported. A file that can't be converted is now
  left out and named ("Left out: Bad.png (couldn't be read)"), with any pages of it already written removed;
  the rest convert. When nothing converts, the error stands and no empty folder is left. Red: 3 failures;
  green, plus Pipeline, per-image over-limit and multi-page TIFF tests (17).
- 2:59 A-suspected: a menu bar job whose Cancel came after it had saved its files dropped the result and left
  the files (Combine and the start window already took them back). AppModel now discards a late result the same
  way, and Split checks for Cancel while writing parts and removes the parts it wrote if stopped partway.
  Red by reading only: both are timing windows a unit test can't hit reliably. Green: PDFEngine, RunFolder,
  ShrinkBigger and M7 tests (20) and the build.
- 3:00 A-suspected, not reproduced: "a 1-bit TIFF scan is embedded as 8-bit". ImageIO saves a TIFF at depth 8
  even when asked for CCITT G4, and embedding that gives a 22 KB PDF from a 43 KB TIFF. Left as is; a real
  1-bit TIFF from a scanner would be needed to check it.
- 3:00 Full test run started (every class), after A1–A6, B1–B5 and the three confirmed suspected items.
- 3:02 Full test run: 408 tests, 0 failures (TEST SUCCEEDED, exit 0).
- 3:02 While that ran (about 3 minutes, no builds possible), I checked the claude CLI's flags for Phase 3 with
  one tiny prompt (tools [] and MCP [] with `--setting-sources ""`) and drafted `Engine/AIAnalysis.swift`. It
  stays uncommitted until Phase 3; back-end work goes on until 4:00.
- 3:04 B-suspected, now confirmed: the "new text now overlaps other content" warning used where paragraphs
  started, not where they'd been moved: it warned about a paragraph moved away, and stayed quiet about one moved
  underneath or an edit moved onto another. The move rule ("text goes with the piece it's in; none if deleted")
  is now one function, `PageMove.offset(of:page:in:)`, used by both the stamping and the warning. Red: 3/3;
  green, plus overflow, move-neighbour, Move, SignEdit and paragraph-gap tests (16).
- 3:05 B-suspected, now confirmed: To-Do rebuilt between a page change and its new pages appearing read the
  session's new order against the viewer's old pages (deleting a blank cover put page 2's signature line on the
  deleted cover). refreshTodo now waits while pages are pending; the swap refreshes it. Red: spot listed on the
  cover; green, plus sidebar, to-do kinds and page plan tests (56).
- 3:06 A-suspected: one LibreOffice profile for every copy of Stitch, while the one-at-a-time gate spans one
  app, so the Debug build and the installed app converting at once shared it. The profile folder is now named
  for the app's bundle ID. Red by reading (the old folder was fixed as com.liamblackshawbrown.Stitch; the Debug
  build's ID ends in .debug, and the old property was private). Green, plus Engine, Security and
  Office-fallback tests (17). Note: the Debug build sets LibreOffice up once more on its first conversion.
- 3:06 A-suspected, left as is: MuPDF's bake (used before Shrink and OCR) draws a print-only (NoView) watermark
  onto the page. Shrink and OCR redraw pages and drop annotations anyway, so the other choice is losing the
  watermark; both are rare, and changing MuPDF's bake isn't worth the risk.
- 3:07 B-suspected, now confirmed: an original over 200 pages skips the background text read but was marked as
  read, so after deleting down to under 200 pages, To-Do read every page's text on the main thread at once (M11
  again). Text counts as read only when every page was. Red: page 101 handed out as already read; green, plus
  sidebar and to-do tests (31).
- 3:08 B-suspected, now confirmed: a rebuild whose changed pages were all deleted from the plan swaps nothing
  in, and its working copy stayed on disk untracked until the tab closed. `ShownCopies.show` now hands back a
  copy no page comes from, and that copy doesn't become the session's working copy. Red: [] instead of the
  copy; green, plus ShownCopies, page plan, Move and SignEdit tests (33).
- 3:08 B-suspected, left as is: a whole swap deletes the older copies even if the new copy fails to open. Opening
  a file Stitch just wrote practically never fails, and the copies being viewed stay readable after deletion
  while they're open.
- 3:10 Found by probing (not on any list): an upright JPEG goes into a PDF as its own bytes, and those carried the
  photo's GPS location and IPTC city into every PDF made from it (Convert to PDF, Merge, Combine), whatever the
  "Remove location" setting said. Photos now go in with their metadata removed, losslessly (same pixels, colour
  profile kept, still JPEG). Red: city and GPS both found in the PDF; green, plus Engine, Pipeline, TIFF, fax,
  thin-image, convert and M7 tests (26).
  Ruling: always, not only when "Remove location from photos" is on. Why: a PDF reader never shows a page
  image's EXIF, so it can only leak; and the panel's setting and its caption ("When converting to JPEG") stay as
  they are. Cost if wrong: someone who wanted GPS kept inside a PDF's images loses it (JPEG output still follows
  the setting).
- 3:11 Found by reading AutoFill: Fill My Info put your details into fields for someone else ("Child's Name",
  "Dependent Name", "Attorney Email", "Notary Name", "Dentist Phone"…), and read "Applicant_fName" as your full
  name (the f/l-name rejoin only looked at the first word). Added those people to `otherPeople` (only words that
  can't hide inside others: "son" would catch "person"), and the rejoin works after a prefix and for "m name".
  Red: 12 failures; green, plus AutoFill, SignEdit, to-do kinds and sidebar tests (45).
- 3:14 Real-app check after the back-end fixes: `-StitchDemo app-flow` on the Debug build gave 24 PASS, 0 FAIL.
- 3:15 Found by reading AutoFill: a form with one "Address" box and no City, State, ZIP or line-2 boxes got only
  your street from Fill My Info. With none of those boxes on the form, the address box now gets the whole
  one-line address. Red: street only; green, plus AutoFill, SignEdit and sidebar tests (39).
- 3:20 Reviewer C (fresh hunt over SaveCopy, OutputNaming, SmartOrder, TextLayout, FontMatcher, PagePlan,
  FindReplace, HistoryLog, CSV, Office and FormBridge) found 7, each reproduced. Report:
  /private/tmp/claude-501/s/215752541522/scratchpad/hunt-c/REPORT.md. Nothing found in OutputNaming, SmartOrder,
  PagePlan, HistoryLog or OfficeConverter.
- 3:20 C4: Save Copy As could replace the original once Finder had moved it while its tab was open: the guard
  compared paths against the place the tab opened. The original's file identity is now taken at open (and
  other tabs' too), and a save onto a file with that identity is refused. Red: no error, original overwritten
  (16820 vs 10630 bytes); green, plus 15 saving-related classes (116 tests).
- 3:21 C1: Acrobat's "pick one" check boxes (one field name, a different value per box) were read last-box-wins,
  so a ticked first box read "Off": the tick wasn't saved, didn't mark the window edited, and a rebuild unticked
  it; putting values back ticked every box. Read like radio buttons now (the ticked box's value), and a box is
  ticked only for its own value. Red: 4 failures; green, plus signing, save, edit-session, AutoFill, sidebar,
  page-action, security and H4/M2 tests (105).
- 3:23 C3: an edited block was redrawn in the font of its first letter (a Wingdings "§" bullet turned the text
  into symbols, a Symbol "•" turned Times into Helvetica, a bold "Note:" made it all bold). The block's style now
  comes from the font most of its letters share, and symbol fonts never set it. Red: 4 failures; green, plus
  every class that reads text blocks (157 tests in two runs).
- 3:24 C2: editing a block whose pieces share a baseline (a label and its value, a bullet and its text: MuPDF
  makes each piece its own line) stepped every piece after the first a line lower and shrank the block to 80%.
  A piece on the same baseline as the one before now stays on that row at its own x, unless the piece before
  wrapped. Red: baselines 190.2/203/215.8… for 192/192/208…, shrunk; green, plus 25 text-block classes (158).
- 3:28 C6: a CSV that isn't UTF-8 was always read as Windows Latin 1, so a Mac Roman one (Excel for Mac's plain
  CSV) came out "RenŽe, MontrŽal, OÕBrien, ZŸrich". Mac Roman is now used when it reads with fewer oddities
  (capitals inside lowercase words, stray symbols); a tie keeps Windows Latin 1. A first try that scored
  letters picked Mac Roman for a Windows file with only curly quotes, so it counts damage only. Red: 1 failure;
  green, plus every class that converts CSVs (59).
- 3:30 C5: a CSV cell taller than a page was cut at the page's height: a 600-word notes cell kept words 1–332
  and the rest were in neither the page nor its text. A row taller than a page is now split into rows that
  each fit, cut where CoreText's frame ends, and the pieces go on in the rows below (onto the next page).
  Layout's pagination is its own step (`paginate`), so the split rows are paged with the same widths. Red:
  268 words missing; green, plus every class that converts CSVs (62).
- 3:31 C7: Find (PDFKit, full case folding) matched "strasse" in "Hauptstraße", but Replace lowercases letter by
  letter and found nothing ("Couldn't find that text…"). Ignoring case, Replace now reads "ß"/"ẞ" as "ss" on both
  sides, as ligatures are spelled out; matching case stays literal. Red: 4 failures; green, plus Find/Replace
  classes (39). All 7 of reviewer C's findings are fixed.
- 3:31 Ledger note: after the GPS fix (54cdcf8), a CMYK JPEG probe confirmed the lossless copy keeps the Adobe
  APP14 marker and identical pixels, so stripping metadata doesn't change colours.
- 3:40 Reviewer D (MuPDF shim, stamps, page moves, To-Do, AutoFill, thumbnails, signing, OCR) found 4, each
  reproduced. Report: /private/tmp/claude-501/s/215752541522/scratchpad/hunt-d/REPORT.md.
- 3:40 D1: a form field placed far off the page (/Rect [1e20 …]) crashed To-Do and My Info: their ids turned the
  position into an Int, which traps (in Release too). Positions now go into ids through `positionKey`, which
  writes out values that don't fit. Red: the test host crashed; green, plus To-Do and AutoFill tests (39).
- 3:42 D3: on a page whose content has more Q's than q's (some broken generators write that), a stray Q undid the
  q Stitch wraps the page in, so the page's cm moved every stamp (signatures, text boxes, edited text, moved
  pieces) in PDFKit, Preview and the saved copy; MuPDF ignored it, so Stitch's own reads looked right. The shim
  now counts those Q's and puts a q in front for each. Red: signature drawn exactly (200, 300) away (0 dark
  pixels in place, 189 there); green for one, two and mixed stray Q's, plus 22 stamp/move/save classes (112).
- 3:43 D2: a form field whose name is over 255 bytes (deeply nested, or a 90-character CJK name) was silently left
  empty in the saved copy: MuPDF's field list cuts names at 255 bytes, so the name matched nothing. When the
  list doesn't match, Save now sets the field by its full name, and still skips a field that isn't there. Red:
  both long fields empty; green, plus form, save, signing and security tests (47).
- 3:44 D4: Edit PDF grouped a page's pieces by comparing every pair on the main thread (8,000 small drawings
  about 5 s, 20,000 about 30 s, window frozen). It now sweeps left to right, checking each piece only against
  pieces that start before it ends; the groups are identical (checked against every-pair grouping on 400
  random boxes). Red: 5.55 s for 8,000; green, plus move and edit-session tests (63). All 4 of reviewer D's
  findings are fixed.
- 3:46 Full test run after reviewer C and D fixes: 449 tests, 0 failures (70 s).
- 3:48 Reviewer D's unprobed note, now proved: damaged Keychain data was copied aside only if no copy existed yet,
  so a second, different damaged value (after another format change) was lost when saved over, while the
  message still said "a copy is kept". The newest copy now always goes in the named slot and older ones move
  down (up to 5); the same bytes found again copy nothing; Remove All Data removes every copy. Red: second
  value not kept; green, plus Keychain, storage, onboarding and sign/edit tests (35).
- 3:48 Swept the app for D1's kind of crash (Int(...) on a number read from a PDF): page rotation comes from a
  32-bit value, OCR bitmap sizes are capped at 4000 px, text box sizes are clamped to 4–144 pt. No other trap.
- 3:51 App-flow demo after the reviewer D fixes: 24 PASS / 0 FAIL. Phase 2 (back end) ends here.
- 3:51 Welcome-flow demo: 10 PASS / 0 FAIL. Checked reviewer D's side note on MuPDF's capped field values (511
  bytes) and on-states (63): Stitch reads only names from that list (now with the full-name fallback), and a
  cut UTF-8 tail decodes to a replacement character, not a crash. Nothing to fix.
- 3:52 Checked D3 on the other path that draws after a page's content, moving a piece in Edit PDF: on a stray-Q
  page the moved piece lands where it was dragged and its neighbour stays. It passes on the shim from before
  the D3 fix too (redaction rewrites the page's content), so moves were never affected; kept as a guard
  (StrayRestoreMoveTests), not counted as a fix.
- 3:54 Full test run at the end of the back-end phase: 452 tests, 0 failures (64 s).
- 3:55 Release build (the configuration install.sh ships) built into build/DerivedData only, /Applications not
  touched: BUILD SUCCEEDED with no warnings in Stitch's own files.

## Phase 3: Ask AI (uses the person's own Claude Code CLI), 3:56 to 7:00

- 3:56 Back-end work ended at 3:55 (Release build check); 3:55 on is counted here (rereading the AI code). Found
  in that reread: Stop then the same button again let the first run's late finish mark the new run Stopped.
  Fixing with a per-run id before the code goes in.
- 3:58 Ask AI wired in: the sidebar's ⌘7 panel (sparkles), with AIAnalysis (prompt, page budget, stream parsing,
  page citations), AIRunner (runs claude -p with no tools, MCP, settings, slash commands or saved session, in
  one empty folder, prompt on stdin; timeout, idle timeout, Stop), the panel (Summarize, Key dates, What to
  do, Fine print, Explain the selected text, a question box; "(p. N)" goes to that page; "What was sent"),
  and the document-ai demo screen. Tests are new with the feature (fake CLIs for the runner): AIAnalysis 16,
  AIRunner 7, answer text 4. Fixed while wiring: a Swift 6 isolation error in the cancel test; bullets show
  as • (red, then green); "Clauses to check" cut off in the 2-column grid, now "Fine print". 69 + 4 green.
- 4:03 Ask AI checked in the real app (Debug, sample PDF, the person's own claude CLI, 5 real requests):
  Key dates streamed in about 10 s with (pp. 1–5) links; a typed question ("What heading is on page 4?")
  answered "Outlook" (p. 4), and clicking (p. 4) went to page 4; Stop showed "Stopped." and left no claude
  process; Summarize again right after Stop finished normally (the run-id fix); Explain the selected text
  explained the selection with (p. 4). Dark checked in the real window (-StitchDemoAppearance dark): light text,
  readable links. Fixed from what I saw: the panel moved 2 pt when Stop came and went (fixed height); wrapped
  bullet lines ran back to the margin (the answer is now drawn paragraph by paragraph with hanging bullets and
  numbers; AIAnswerParagraphTests red, then green); "What was sent" said "your question" after a quick button.
- 4:05 Ask AI when Claude Code can't answer: captured what claude -p really prints when not signed in (an empty
  CLAUDE_CONFIG_DIR): a made-up "assistant" message carrying the error, then an error result. The parser showed
  "Not logged in · Please run /login" as the answer, and the panel showed it raw. Error messages are no longer
  taken as answers, and failures are said in plain words (not signed in → open Terminal, run claude, sign in;
  too old → claude update; usage limit; busy); anything else is shown as Claude Code said it. AIFailureTests red
  (against a pass-through stub), then green, plus AIAnalysis and AIRunner (24).
- 4:08 Checked in the real app: an empty CLAUDE_CONFIG_DIR for one Debug launch (Liam's sign-in untouched) made
  Summarize say "Claude Code isn't signed in on this Mac. Open Terminal, type claude and press Return, sign
  in, then ask again."
- 4:08 Answers are kept per request while the viewer shows the same document: asking again shows the kept answer
  at once ("Answered earlier." and Ask again) instead of running Claude again; rearranging or editing pages puts
  a new document in the viewer, so those answers aren't reused (held weakly, so a new document can't match a
  freed one's address). AIKeptAnswerTests red (no such API), then green (5). In the real app: Key dates, then
  Summarize, then Key dates came back instantly with "Answered earlier. Ask again".
- 4:08 Seen once, not reproduced: a file opened 3 s after launching the Debug app didn't open (the start window
  showed; Recent opened it). The same launch-then-open worked the 3 other times this session.
- 4:13 Ask AI reads scans: pages with no text layer are read with OCR (Vision, on this Mac, in memory; the file
  isn't changed), up to 40 per ask, with "Reading scanned page 2 of 5…" while it works; Stop cancels the
  reading too. The prompt tells Claude which pages came from OCR, and "What was sent" says "Pages 1–3 were
  scans, so Stitch read them on this Mac first." Before, a scan only got "This PDF has no text to read".
  AIScanReadingTests red (no AIPages), then green (4), plus the AI suites (38). In the real app: a 3-page
  image-only lease showed "Reading scanned page 1 of 3…", then a correct summary (rent $1,200 (p. 1), 1 March
  2027 to 28 February 2028 (p. 2), $2,400 deposit (p. 2), no pets (p. 3)); the file's SHA-1 was the same after.
- 4:15 Ask AI follow-ups: a question typed while a finished answer is shown follows up on it (the field reads
  "Ask a follow-up"); the earlier answer goes along in <earlier_answer> tags, as data (neutralized, at most
  6,000 characters, its title can't end the attribute), and the system prompt says to answer from the document.
  The answer's header says "Following up on “Key dates”"; the field clears once asked. AIFollowUpTests red (no
  such request), then green (5), plus AIAnalysis, kept answers and scan reading (29). In the real app: Key dates,
  then "Which day of the week is that?" answered about 9 January 2027 (pp. 1–5) and noticed it's a Saturday.
- 4:18 Ask AI from ⌘K: "Ask AI…" in a PDF's actions opens the panel (sends nothing); typing "ask …", "ai …" or
  "claude …" offers "Ask AI: “…”" first, subtitled "Sends this PDF's text to your Claude Code". A query
  without one of those words (a file name, "key dates", "askew drawings.pdf", "claudette.pdf") never offers
  it, so Return on a search can't send the PDF by accident. CommandBarAskTests red (no aiQuestion), then
  green (2), plus CommandMatchTests. In the real app: ⌘K, "ask how much is the rent", click: the panel
  opened and answered $1,450 per month (pp. 1–5).
- 4:20 Ask AI says when an answer is about old pages: the state keeps (weakly) the document an answer was asked
  about; when the viewer swaps in rearranged or edited pages, the answer shows "The pages have changed since
  this answer, so its page numbers may be off." and its "(p. N)" stop being links (page 2 may be another page
  now). Changes while it's still writing count too. AIStaleAnswerTests red (no such API), then green (4), plus
  kept answers, follow-ups and answer text (19). In the real app: Summarize, then Page > Rotate Right: the note
  appeared, the citations turned plain, Ask again was offered.
- 4:22 Fixed a bug in this phase's own Ask AI code: after editing text, Ask AI read the text from before the edit
  (the viewer document's file URL; a text edit swaps pages inside that document, from a newer working copy),
  and a kept answer from before the edit would have been shown again as current. It now reads the session's
  latest working copy (display order), and an edit makes the answer shown stale and drops kept answers; a stale
  answer is never kept. AIEditedTextTests (a real window, a real text edit) red for both reasons ("Rent page 1"
  read after editing to "Rent is 1500 dollars"; the kept answer reused), then green, plus the AI suites (20).
- 4:24 Right-click selected text in the PDF: "Explain with Ask AI" comes first in PDFKit's menu, opens the panel
  and explains that text; with nothing selected it isn't offered. ExplainMenuTests (PDFKit's own menu, built in a
  real window) red (the menu had only PDFKit's zoom and display items), then green (2). Not right-clicked in the
  real app: a context menu would take the screen from Liam (background control can't open one), so this one is
  covered by the test only. The panel's Explain button, which this calls, was checked in the app earlier.
- 4:25 Settings → General → Ask AI model: Claude Code's default (nothing passed), Fable, Opus, Sonnet or Haiku
  (the CLI's aliases, passed as --model); saved like the other settings, and a saved value that isn't one of
  those aliases falls back to the default, so nothing else is ever passed to the CLI. AIModelSettingTests red
  (no setting), then green (4), plus AIAnalysis and AIRunner (26). The real CLI with the app's flags and
  --model haiku answered from claude-haiku-5-5. Settings drawn with winshot: the picker sits under Touch ID with
  "Ask AI uses your own Claude Code and its sign-in. Nothing is sent until you ask."
- 4:28 `-StitchDemo ai-flow -saveFolder <dir>` (Debug): drives the Ask AI panel in a real window against a
  stand-in script for claude that streams canned answers and logs each call (so a kept answer can be shown
  not to run it again), answers as the real CLI does when not signed in, or never answers (for Stop). 18 checks:
  streaming, what was sent, one call per ask, kept answer without a call, Ask again, follow-up carries the earlier
  answer, field cleared, Stop leaves no process, not signed in said plainly and not shown as an answer, an edit
  makes the answer stale and the next ask reads the edited text, a turned page unlinks citations, the original
  untouched. First run 17/18: my own check expected 1 page but the demo lease has 3; checked against the real
  page count, 18 PASS / 0 FAIL. Debug only: the stand-in is set through a #if DEBUG override.
- 4:29 More of Claude Code's failures in plain words: its newer limit wording ("5-hour limit reached ∙ resets 3pm",
  "Weekly limit reached …") now reads as a usage limit and keeps when it resets; no internet (connection error,
  fetch failed, ENOTFOUND, ECONNREFUSED, timed out) says "Claude Code couldn't reach Anthropic. Check your
  internet connection, then try again."; "Prompt is too long" says the PDF has too much text for one ask.
  AIFailureWordingTests red (8 failures), then green, plus the earlier failure, runner and analysis tests (27).
- 4:30 Guard (not a fix: green on first run): AIPasswordTests. A password-protected PDF is read with its password,
  a locked scan is read with OCR, and without the password nothing is read or sent.
- 4:35 Ask AI "Name it": Claude suggests a file name that says what the PDF is ("Tenancy Agreement – $1,200 Monthly
  Rent – 2027" for a scan called scan0001.pdf), with a "Rename to …" button that does the same rename as clicking
  the title (only the file moves). Whatever Claude replies is cleaned before it can become a name: lead-in lines,
  quotes, a "Name:" label, citations, ".pdf", control characters, slashes, colons and leading dots go, at most 80
  characters cut at a word, nil without a letter or number. AISuggestNameTests red (no such request), then green.
  Explain moved into the button grid (three rows of two). Checked in the app on the scanned lease: renamed, SHA-1
  unchanged. Found there: a long name pushed the zoom and Edit Text tools into the toolbar's overflow (next fix).
- 4:36 A long file name pushed the zoom and Edit Text tools into the toolbar's overflow menu (found renaming from
  Name it). The toolbar gives the title its fitting width rather than shrinking it, so lowering the name's
  compression resistance only pinned it at its 90-point minimum (tried, reverted). The title now asks for at
  most 270 points and a longer name truncates in the middle. TitleWidthTests red (asked for 340), then green.
  Checked in the app at 1100 points wide: every tool shows.
- 4:37 Kept answers are keyed by the model asked: after choosing another model in Settings, the same question runs
  again instead of showing the other model's answer; the model is the one the run started with, not the setting
  when it finished. AIKeptModelTests red (3 failures with the parameters stubbed), then green with the other
  kept, stale, edited, follow-up and model tests (23); ai-flow still 18 PASS / 0 FAIL.
- 4:41 Note: from about 4:38 the Mac's screen is locked and its display asleep (CGSession says locked), so no
  window can be captured (app_screenshot and screencapture both fail; the Debug app's main thread was sampled
  idle, so Stitch is fine). In-app checks from here go through the self-driving demos and winshot.
- 4:41 ai-flow checks Return in the question field for real: the field is found in the window, each key of
  "Is there a deposit?" is sent as a key event through AppKit's field editor (the question fills), then Return,
  which runs a follow-up through SwiftUI's onSubmit. 20 PASS / 0 FAIL. (Closes "Return in the field unverified".)
- 4:43 A page citation no longer breaks across lines ("(pp." ending one line, "1–5)" starting the next): the panel
  draws AIAnswerText.displayed, which is linked with each citation's spaces made no-break and its dashes joined
  (word joiners). Copy still copies the answer as sent. AICitationWrapTests was red against linked (6 failures);
  rewriting linked's characters then broke two earlier green tests that pin "the words are unchanged", so linked
  stays as it was and drawing goes through the new displayed. The new test (never green) was pointed at
  displayed with its assertions unchanged. 12 answer-text tests green; winshot document-ai shows "(p. 1)" moving
  to the next line whole. (Closes "the citation can wrap in the middle".)
- 4:47 Quitting Stitch now stops any claude still answering. Closing a tab already cancelled its ask, but
  applicationWillTerminate only cleared the work folder, so a running claude outlived Stitch, using the
  person's Claude usage for an answer nobody would see. AIRunner keeps its live runs and stopAll() stops them;
  the app delegate calls it on quit. AIQuitTests red against an empty stopAll (the tool was still running), then
  green with the runner tests (9). ai-flow now quits through the real delegate while a slow answer runs: 23 PASS
  / 0 FAIL.
  Found doing it, in my own demo: its "no Claude Code is left running" check after Stop passed vacuously. The slow
  stand-in execs sleep, so a pgrep for its folder never matched; it now writes its pid, and the flow checks that
  pid is running before Stop and gone after. And after the text edit the stand-in mislabeled the slow ask
  ("slow+edited") and answered at once; its branches now use the kind before that suffix.
- 4:51 Ask AI about some pages: select pages in the Pages panel (Edit mode bar's ✦ button, or right-click → Ask AI
  About These Pages) and the Ask AI panel shows "Only pages 2, 3" with an × for the whole PDF. Only those pages
  are read (and only they are scanned with OCR) and sent, the prompt says "Only pages 2, 3 of this 5-page
  document are included", kept answers are kept per set of pages, and rearranging the pages drops the choice
  (the numbers would be other pages). For long PDFs past the send limit, and questions about one part.
  AIPageScopeTests red (6 failures with the new parameters stubbed), then green; 70 AI and sidebar tests green.
  ai-flow asks about page 2 of the lease: only <page number="2"> reaches the stand-in, the note is there, What was
  sent says page 2, and × brings the whole-PDF answer back at once: 27 PASS / 0 FAIL. New winshot screen
  document-ai-pages (light) shows the chip and placeholder; document-pages-edit (dark) shows the bar fits.
- 4:56 Ask AI: Compare with… another PDF (two versions of a lease, say). A menu under the six buttons lists the
  other open tabs plus "Choose a PDF…" (an open panel, the file only read). Both PDFs go to Claude, the other in
  <other_document> tags that its text can't close (neutralized like the rest), sharing the same length limit (this
  one gets half, the other the rest); the system prompt tells Claude it's data too and to cite it "(other p. N)",
  which never becomes a link into this PDF. An open tab is read as its viewer shows it, with its password. What was
  sent names the other PDF and its pages. A follow-up on a comparison sends the other PDF again. Comparisons are
  never shown from earlier, since the other file can change where this document can't see it.
  AICompareTests red (11 failures on stubs; the citation guard passed already, as a guard), then green; the
  never-reused test red, then green; 76 AI and sidebar tests green. ai-flow opens "Lease v2.pdf" in a second tab,
  compares, follows up and checks the second file was never written: 32 PASS / 0 FAIL. winshot document-ai in
  light and dark shows the menu row.
- 4:59 Ask AI: "Ask about the rest: pages 41–80" under an answer that ran over the send limit (a PDF past about
  90,000 characters of text). It asks the same thing about the pages left out, through the page scope; if those
  still run over, it offers what's still left. The page that crossed the limit is asked whole the next time,
  unless it was the first page sent (alone over the limit, it would be cut again forever). Not offered for a
  comparison, follow-up, explained passage or suggested name. AILeftOutTests red (3 failures on a stub returning
  nil), then green; 48 AI tests green. ai-flow sets a small Debug-only send limit (aiBudgetOverride) so its
  3-page lease runs over: offered pages 2–3, asking sends only them, then offers page 3: 35 PASS / 0 FAIL.
  winshot document-ai-pages (dark) now shows a cut-short answer with the link.
- 5:00 Ask AI: "prompt is too long" now says to select some pages in the Pages panel and choose Ask AI (or
  Explain a selection), instead of the vaguer "try a question about one part of it", which asked the whole PDF
  again. AITooLongWordingTests red (2 failures), then green with AIFailureWordingTests and AIAnalysisTests.
- 5:03 Ask AI: Key dates → "Add 3 Dates to Calendar…". New engine file AICalendar: Foundation's date detector reads
  the answer line by line, on this Mac (no second Claude call); only dates written with a year count, since "the
  1st of each month" or "Friday" would land on a guessed day. "March 1, 2027: the lease starts (p. 1)" becomes the
  all-day event "The lease starts" with "From “Lease.pdf”, page 1" in its notes; a date inside a sentence keeps
  the sentence. The .ics (CRLF, escaped text, folded at 75 octets without splitting a character, a leap day
  ending March 1) goes in the work folder and opens in Calendar, which asks which calendar to add them to.
  AICalendarTests red (14 failures on stubs), then green. ai-flow: the stand-in's Key dates answer now has a dated
  line, Add to Calendar hands over an .ics with DTSTART 20270301 from the work folder: 37 PASS / 0 FAIL. winshot
  document-ai shows the button counting 3 of the demo's 4 dates. Not done: importing into Calendar for real (it
  would add events to Liam's calendar, and the screen is locked).
- 5:06 Ask AI: not signed in → "Sign In in Terminal…". It writes "Sign in to Claude Code.command" (mode 700) in an
  empty work folder and opens it in Terminal: it says what to do, cd's there and execs the person's own claude
  (the path Stitch found, single-quoted), which walks them through signing in. Only on their click; no flags, so
  never --bare. AIAnalysis.notSignedIn is now the one constant for that message, AIState.needsSignIn reads it.
  AISignInTests red (5 failures on stubs), then green; a third test runs the script in zsh with a stand-in claude
  under a path with a quote and a space. It passed first time (a guard), so I checked it by breaking the quoting:
  it failed (exit 1), and passes again with the quoting restored. ai-flow: after FAILTEST, the button's script is a
  .command in the work folder running the stand-in: 38 PASS / 0 FAIL. Not done: opening Terminal for real (screen
  locked), and no winshot of the failed state (no demo screen has one).
- 5:06 winshot screen document-ai-signin (Ask AI, not signed in): dark shows the message with Sign In in Terminal… under it.
- 5:09 Ask AI keyboard: opening the panel (⌘7, its rail icon, Ask AI About These Pages) puts the cursor in the
  question field, the way Find does (a focus counter bumped by showPanel); Escape in the field stops an answer
  that's still coming, or else clears the question. Red first in ai-flow: 3 FAILs (the cursor stayed in the PDF;
  Escape did nothing). After: both Escape checks PASS, with real key events through the field editor. The focus
  check can't be made here: SwiftUI moves focus only in the key window, and with the screen locked no window is
  key (Find, the established case, doesn't move it either in the same run). ai-flow now writes it as SKIP with
  that reason while the window isn't key: 40 PASS / 1 SKIP / 0 FAIL. Unverified: ⌘7 then typing, by hand.
- 5:10 CLAUDE.md: the Ask AI notes now cover AIPages, AICalendar, stopAll, what ai-flow drives (and its SKIP lines), kept answers per request/pages/model, chosen pages, comparing, and the two files handed to Calendar and Terminal.
- 5:12 Full suite at 9d5f6b4: 554 tests, 0 failures.
- 5:12 Ask AI: in a comparison, "(other p. N)" is a link to that page of the other PDF: it brings its tab forward
  (or opens the file, read only) and goes to the page. Only pages of the other PDF that were sent link; this PDF's
  "(p. N)" are unchanged. The citation parser is now shared (citations / otherCitations). AIOtherCitationTests:
  I wrote the implementation before running them (the build folder was busy with the full suite), so I made the
  red honestly afterwards: with otherCitations stubbed back to [] they failed (4 failures in the 2 link tests;
  the one-line test passes vacuously on the stub), then green with it restored, along with AICitationWrapTests,
  AICompareTests and AIAnalysisTests (32). ai-flow: the stand-in's comparison cites "(other p. 2)"; the link is
  there and following it puts the Lease v2 tab on page 2: 41 PASS / 1 SKIP / 0 FAIL.
- 5:14 Settings → Ask AI says where Stitch found Claude Code ("Uses Claude Code at ~/.local/bin/claude.") or, if it
  isn't found, how to get it. A file check only: nothing is run. AICLIStatusTests red (5 failures on a stub),
  then green with AIAnalysisTests (19). winshot appsettings (light) shows the line.
- 5:17 Ask AI: the send arrow by the question field has a VoiceOver label ("Ask") and a tooltip ("Ask (Return)");
  without one, VoiceOver reads the symbol's name. Build-checked only. I tried to check it two ways and neither can
  see it here: walking the accessibility tree from inside the app reaches the toolbar's buttons but none of the
  sidebar's SwiftUI ones (that check was dropped, not committed), and reading it from outside needs a capture of
  the window, which fails while the screen is locked.
- 5:18 app-flow: 24 PASS / 0 FAIL.
- 5:18 Ask AI: a model chosen in Settings that the account can't use ("There's an issue with the selected model …
  Run /model …", or the API's not_found_error for a model) now says to choose another in Stitch's Settings → Ask AI
  model (or Claude Code's default), not to run /model. AIModelFailureTests red (4 failures), then green with the
  other wording, sign-in and analysis tests (25).
- 5:21 Ask AI: a comparison goes out of date when the other PDF's tab is edited or its pages rearranged or turned.
  The answer says "“Lease v2” has changed since this answer. Ask again to compare it as it is now." and its
  "(other p. N)" links stop; this PDF's own page links keep working. A follow-up or a new ask reads it again and
  clears it. AICompareStaleTests red (1 failure on a stub; the other 3 are guards), mutation-checked (matching any
  file fails the guard), green with the compare, stale and citation tests (20). ai-flow: turning a page in the
  Lease v2 tab marks the comparison out of date; 43 PASS / 1 SKIP (focus, screen locked) / 0 FAIL.
- 5:22 Correction to the 5:17 line (3de1bb4): the send button already had a VoiceOver label ("Ask") and tooltip, set
  after .disabled; I missed them and added a second pair, so "without one, VoiceOver reads the symbol's name" was
  wrong. The duplicates are removed; one label ("Ask") and one tooltip ("Ask (Return)") remain. Build-checked.
- 5:24 Ask AI: an Earlier menu (clock icon by Copy) lists this PDF's earlier answers, newest first, with the pages
  each was about; choosing one shows it again and sends nothing. Never the one shown, a comparison (always asked
  afresh), another document's or another model's. AIEarlierAnswersTests red (7 failures on stubs), green with the
  kept-answer tests (11). ai-flow: Key dates listed and shown again with no new call; 45 PASS / 1 SKIP / 0 FAIL.
  The menu itself is not drawn in a winshot (the demo screens keep no answers).
- 5:29 Review finding 1 (confirmed by reading: the working copy has no overlays): text under a white text box went
  to Claude, though Save redacts it. Now left out everywhere Ask AI reads: the page text (characters whose middle
  is under a white box), OCR of a scan (the box painted white before reading), a document with no file, the other
  tab of a comparison, and an Explain selection that runs across a box. AICoverBoxTests red (4 failures, then 1
  for the selection helper; the first selection run failed on my test's setup, a freed document, fixed before the
  behavioural red), green (5). ai-flow, in the app: a white box over "EDITEDMARK" keeps it out of a summary and an
  explained selection; 47 PASS / 1 SKIP / 0 FAIL. The in-app check was not mutation-checked. Text boxes and form
  values the person typed are still not sent (the reviewer's side note): left as is.
- 5:31 Clock: the Mac went to sleep at 01:14:09 on 1% battery and woke from hibernate at 11:25:45 on the charger
  (`pmset -g log`: 36696 s asleep), between the 5:24 commit and this one. From here every stamp is working time:
  wall time less that sleep. The line above first read 15:42 (wall time); it is 5:29 of working time.
- 5:33 Review findings 2–5, each confirmed by a red test (AIReviewStateTests: 4 failures on behaviour):
  2. "Ask about the rest" is no longer offered once the answer is stale (its page numbers were from before).
  3. "Claude Code isn't installed" no longer disables the whole panel: clicking any ask looks for it again. A kept
     answer shown clears the note. (The disabling itself is UI, build-checked only.)
  4. Clicking the request that's running, after choosing other pages, now asks about those pages (it was dropped).
  5. Chosen pages are dropped when the document they were chosen in is gone (weak reference freed after a swap).
  Green with the left-out, scope, stale, kept and earlier tests (27). ai-flow 47 PASS / 1 SKIP / 0 FAIL.
- 5:34 Review findings 7 and 8:
  7. The other PDF's file name goes into the compare instruction escaped (no tag can open, no quotes or line
     breaks) and cut at 80 characters. AICompareNameTests red (3 failures), green with the compare and analysis
     tests (26); the old test that the instruction names “Lease v2” still passes.
  8. Comparing a PDF with itself is refused with a message (its "(other p. N)" links had no other tab to go to).
     The other tab is now matched by standardized URL (that part went in with the white-box commit). ai-flow
     check "comparing a PDF with itself is refused" was written after the fix, so it was never seen red;
     48 PASS / 1 SKIP / 0 FAIL. Wrong-page links after the other tab changes were fixed at 5:21 (out of date).
- 5:35 Review finding 6: Claude Code installed with npm under a node version manager is now found (nvm and fnm per
  node version, newest first; volta, asdf, mise, pnpm), and node from those folders is on the PATH it runs with
  (after Homebrew and /usr/local), for installs started by `#!/usr/bin/env node` such as ~/.claude/local/claude.
  Only folders that exist go on the PATH. AINodeInstallTests red (7 failures), green with the runner, analysis and
  status tests (29). Not tried against a real nvm install (this Mac's claude is at ~/.local/bin).
- 5:38 Review finding 9 (rated plausible; confirmed by a red test): a child the tool leaves running with its output
  open kept "Writing…" waiting for the child. AIRunnerChildTests red (waited 20.1 s for a `sleep 20 &`), now 2 s
  after the tool exits the output counts as read to the end. My first version marked the output done before
  parsing its last line (a race that could lose the answer); caught on rereading and fixed before committing:
  the end is handled once, the last line is parsed, then the output counts as done. Green with the runner and
  stop-all tests (8). ai-flow 48 PASS / 1 SKIP / 0 FAIL.
- 5:44 The screen is unlocked again: the Ask AI demo screen in the real window (opened in the background, captured
  with app_screenshot), dark and light: glass, vibrant sidebar and answer draw right. From outside, VoiceOver's
  view names the send button "Ask" and Copy "Copy the answer", which settles the 5:17 item. Seen there and not
  fixed: "Compare with…" is a centred menu as wide as its title, not as wide as the buttons above it;
  .menuStyle(.button) + .buttonStyle(.bordered) didn't widen it (tried, reverted). CLAUDE.md: Ask AI notes for the
  Earlier menu, comparisons going out of date, white boxes, node version managers; "(other p. N) never links"
  was out of date since 404ca4f and is corrected.
- 5:47 Full suite at 0750975: 591 tests, 0 failures.
- 5:47 Ask AI: "What was sent" says "Text under the white box on page 1 wasn't sent." for sent pages with white
  boxes. The Earlier menu tells explained passages apart by their first words ("Plain English: “The Tenant
  shall indemnify the Landlord…”"), not all "Plain English". AICoveredNoteTests and AIEarlierLabelTests red (4
  failures on behaviour; the first run didn't compile because my test named the wrong type for describe), green
  with the cover, earlier and compare tests (24). ai-flow: What was sent names page 1; 49 PASS / 1 SKIP / 0 FAIL.
- 5:48 Real-window checks in the background (another app stayed in front throughout): document-ai-pages (dark) draws
  the "Only pages 2, 3" chip, "Ask about the rest: pages 3, 4" and the expanded What was sent; document-ai-signin
  (light) draws the not-signed-in note and Sign In in Terminal…, with the question field showing its focus ring:
  the field is the window's first responder when the panel opens. That's partial evidence for the focus check
  ai-flow skips (it needs the window key, which it isn't while another app is in front). The demo screen's
  sample numbers are a little inconsistent (pages 2–3 chosen, pages 3–4 named as cut): sample data only.
- 5:52 Ask AI, "What to do": it's told what's already done on this copy, which isn't in the page text: the labels of
  form fields filled in (never their values) and the pages with a signature or initials placed (never the
  signature), in <filled_in> tags (neutralized, named in the system prompt as data), so it doesn't list them as
  left to do. Only for What to do. What was sent says so. AIFilledInTests red (8 failures on stubs), green with the
  analysis tests. The controller part (whatsDone, from the viewer's widgets and the overlays) is build-checked
  only: no in-app check (the ai-flow lease has no form fields).
- 5:55 Second review (opus, read-only, on 8d8c481..HEAD): 3 confirmed, 2 plausible, 2 lower-risk. Fixed:
  1. Comparing with a tab whose pages are still being put in order is refused with a message: its white boxes
     already sat on their new pages while its working copy didn't, so covered text could be sent. (Build-checked;
     no test reaches that moment.)
  2. A comparison, or a follow-up on one, is never kept: Earlier could re-show a follow-up on B while comparing
     with C, and the next question sent C. A kept follow-up comes back with no comparison attached.
  3. The other PDF is matched through symlinks (/tmp is /private/tmp) for its tab, the self-compare guard and
     staleness (AIState.sameFile: the whole path when the file is there, else its folder).
  4. Renaming the other PDF's tab keeps the comparison watching it (otherPDFMoved).
  5. Adding or moving a white box drops kept answers, and the answer shown isn't sent back with a follow-up
     (it may quote what's now covered): the next question is a fresh ask.
  AIReview2StateTests red (9 failures on behaviour across 5 tests; my first symlink version still failed, because
  Foundation doesn't resolve a missing file's path), green with the kept, earlier, compare and stale tests (39).
  ai-flow 49 PASS / 1 SKIP / 0 FAIL. Not fixed (lower risk): a character PDFKit gives no bounds for (the 2nd
  letter of a ligature) is kept even under a box; output arriving more than 2 s after the tool exits is lost.
- 5:57 Ask AI: text under a white box is left out even where PDFKit gives a character no box. Found while checking
  the second review's lower-risk note, with a scratch PDF: after Hoefler Text's "ffi" ligature, later letters have
  (0,0,0,0) bounds, and Times gives some letters a box with no height, so they were kept under a box. Now such a
  character uses its one-character selection's bounds, and one with no position at all is left out (that page
  has a box). AILigatureCoverTests red ("eow" and "ellow" leaked from under the box), green with the cover tests
  (10); its third test checks a line beside the box is still sent whole.
- 6:00 Second review's other lower-risk note (output arriving more than 2 s after Claude Code exits): checked, no
  code change. The continuation resumes once only (cleared under the lock); after a result line the parser ignores
  everything (ended); and AIRunnerLateOutputTests (a streamed answer, then a child writing 4 s later) sees no
  event after the answer is in. It passed on its first run, and it still passed with the line that detaches the
  output handler removed: the mutant survived, so something else also stops late output (likely the runner
  being freed once the run returns, which closes the pipe; not verified). It guards the behaviour, not that line.
  Left: a read already in flight at the instant the 2 s grace ends, which no test can arrange.
- 6:01 Demo: the document-ai screen keeps a Summary before showing Key dates, so the Earlier menu appears in
  screenshots. Live window (dark, in the background): the clock button sits beside Copy at the same weight, and
  VoiceOver reads "Earlier answers". The open menu wasn't seen: a pop-up can't be opened in the background without
  taking the keyboard from whoever is using the Mac. Its items are checked by ai-flow and AIEarlierLabelTests.
- 6:03 Ask AI, my own gap in the finding-5 fix (found on rereading): an answer still coming when a white box was
  added was kept when it landed, so asking the same thing later showed it again. It was asked without the box and
  may quote what's now covered. keep() now refuses it, while answers asked after the box are kept as usual.
  AICoverWhileAskingTests red (2 failures), green with the kept and review tests (24). (I first appended this test
  to the committed AIReview2StateTests, then put it in its own new file: committed tests stay as they are.)
- 6:05 ai-flow: What to do on a form, in a real tab. The demo form's "First Name" is filled with a marker value and a
  signature placed; the prompt Claude Code got lists “First Name” (p. 1) and signature (p. 1), not the unfilled
  “Last Name”, and never the marker. Passed on its first run; mutation-checked: with whatsDone sending the value
  beside the label, the check FAILs. ai-flow 50 PASS / 1 SKIP (focus, window not key) / 0 FAIL. CLAUDE.md's
  ai-flow note lists it.
- 6:07 ai-flow: Explain from the right-click menu, in the real window (it was unit-tested only). With "Late payments"
  selected, the PDF view's menu for a right-click at the selection has "Explain with Ask AI" first; choosing it
  asks once, about that passage. Passed first run; mutation-checked: with the item renamed, it FAILs (and lists
  the menu: Look Up, Translate, Copy…). ai-flow 51 PASS / 1 SKIP / 0 FAIL. CLAUDE.md's ai-flow note lists it.
- 6:09 Full suite: 611 tests, 0 failures (74 s). Rereading this stretch's diff turned up one slip of mine: splitting
  comparisonSource left its doc comment above comparisonURL, run together with that one's own. Moved back
  (comment only; builds).
- 6:12 Ask AI: "Compare with…" is now as wide as the button grid above it. SwiftUI's Menu only sizes to its title
  (the style fixes tried earlier didn't widen it), so it's a full-width button in the grid's style, with a
  chevron, that opens a native menu (compareMenu: the other open tabs, then Choose a PDF…) under the pointer.
  Live window, dark and light: 197 pt wide, like the two 96 pt columns and their gap. ai-flow: the menu lists
  Lease v2 and Choose a PDF…, and choosing Lease v2 compares. Passed first run; mutation-checked (an item that
  does nothing FAILs). ai-flow 52 PASS / 1 SKIP / 0 FAIL. Not seen: the menu itself popping up (a background
  pop-up would take the keyboard).
- 6:13 app-flow 24 PASS / 0 FAIL. Two ai-flow checks that had never been seen red now have been, in one run with two
  mutations: the "that's this PDF" guard removed → "comparing a PDF with itself is refused" FAILs; AIPages.covers
  returning nothing → "text under a white box isn't sent" and "…nor when a selection explained runs across it"
  FAIL. Restored and rebuilt.
- 6:13 CLAUDE.md: kept answers (never comparison follow-ups, dropped on a new white box), What to do's <filled_in>, symlink matching. winshot document-ai still renders (Compare full width; it draws no button icons, as before).
- 6:16 Third review (read-only agent, on 68fb9f9..HEAD): 1 confirmed, 2 plausible, 3 minor. Checked each by reading.
  Fixed here:
  1. (confirmed) What to do is never kept: it depends on fields filled in and signatures placed since, which no
     hook clears kept answers for, so a second click showed the old list ("Sign on p. 2" after signing).
  3. (plausible, real) A white box added in the other PDF's tab now reaches a comparison with it in this tab
     (otherCoversChanged): the comparison shown isn't sent back with a follow-up, as for this tab's own boxes.
  AIReview3StateTests red (3 failures), green with the state tests (35). ai-flow 52 PASS / 1 SKIP / 0 FAIL.
- 6:18 Third review, continued:
  2. (plausible, real) A ticked box was listed by its label, and on many forms each option is its own box
     ("Tobacco use: Yes"), so the label is the answer. Ticked boxes now go by page only ("a ticked box (p. 1)").
  4. (minor) Fields and signatures on pages not being sent (chosen pages) were still listed, and a filled field
     under a white box was named. Both left out now.
  The list is built by AIPages.done (moved from the controller so a test reaches it). AIFilledInPagesTests red
  against a stub (6 failures), green with the analysis tests (22); mutation-checked (boxes listed by label →
  FAILs, "Tobacco" in the prompt). ai-flow 52 PASS / 1 SKIP / 0 FAIL, its form check now through AIPages.done.
  Not fixed (minor): the list is built on the main thread by walking every page's annotations; comparing paths
  now asks the disk (fileExists) on the main thread, which a compared file on an unmounted share could slow.
  The reviewer also noted the ai-flow form check sets the value only in the viewer, so it can't catch a value
  reaching the prompt through page text; true, it checks the <filled_in> list.
- 6:19 Third review's finding 5 (minor): What to do no longer walks every page's annotations in a PDF with no form
  fields (ui.hasFormFields, worked out at load and on each swap). A speed change no unit test can show: the
  filled-in tests (7) and ai-flow (52 PASS / 1 SKIP / 0 FAIL, its form check on a PDF with fields) stay green.
- 6:22 Release build again with all of Ask AI in, into build/DerivedData only (/Applications untouched): BUILD
  SUCCEEDED, hardened (no get-task-allow). Correction to the 3:55 line: that build was incremental, so it showed no
  warnings for files it didn't recompile. A clean Release build showed five warnings in Stitch's own files. Two
  were this session's and are fixed here: a [weak sender] in the close-while-saving waiter (21c589e; the
  controller holds its window anyway, so it's a plain capture now) and a second copy of fieldLabel's deprecated
  toolTip read in AIPages.done (one shared FormBridge.label now). Left, all from before the session:
  PDFCanvas.swift:313 (removeFromSuperview in a nonisolated completion handler) and two deprecated toolTip
  reads (FormBridge.label, AutoFill fields). CloseWhileSavingTests, the filled-in and sidebar tests (36) green.
- 6:23 PDFCanvas.flash (the ring To-Do and Find show on a spot): its last animation's completion handler removed the
  ring with a main-actor call the compiler couldn't place (warning since before the session). It now hops to the
  main queue, safe on any thread. Release rebuild: that warning is gone; Stitch's own files keep only the two
  deprecated toolTip reads. Build-checked only: the ring isn't seen in a test.
- 6:25 Final checks (on 926bad1): full suite 616 tests, 0 failures (77 s); app-flow 24 PASS / 0 FAIL; ai-flow 52 PASS / 1 SKIP (focus: the window isn't key while another app is in front) / 0 FAIL.
- 6:26 Tried to watch the flash ring in the To-Do demo: the screen has been locked since about 12:16 wall clock (display off, CGSSessionScreenIsLocked), so no window can be captured. The ring change stays build-checked.
- 6:26 Third review's finding 6 (minor), partly: AIState.sameFile returns at once when the two paths are written
  the same way, so the usual case doesn't ask the disk; differently written paths still do (resolving symlinks
  needs it). The Compare with… button tells VoiceOver it opens a menu (it's a plain button now). Comparison and
  state tests (23) green; ai-flow PASS 52 / SKIP 1 / FAIL 0.
- 6:27 Guard test for AIPages.done's signatures and initials (display pages, only pages being sent): AIFilledInSignatureTests, passed first run, mutation-checked (filter on sent pages removed → FAILs). Restored and rebuilt.
- 6:28 Guard test for AIState.sameFile with real files: a file through a symlinked folder, a file renamed away (matched by its folder), and a different file. AISameFileTests passed first run; mutation-checked (symlink resolution removed → 2 FAILs). Restored and rebuilt.
- 6:29 ai-flow check: rename the other PDF from its title, then turn one of its pages; the comparison follows the new name (comparedWith is "Lease 2027.pdf") and goes out of date. Mutation-checked (the rename's otherPDFMoved call removed → FAIL, still watching "Lease v2.pdf"). Restored and rebuilt; ai-flow 53 PASS / 1 SKIP / 0 FAIL. CLAUDE.md's ai-flow note updated.
- 6:30 The 6:00 surviving mutant, explained (it was a guess then). Two guards each stop output that arrives after
  the answer is in: endOutput detaching the read handler, and that handler holding the runner weakly, so once
  run returns nothing receives it. Mutants on AIRunnerLateOutputTests: both removed → FAIL (1 late event); only
  the weak capture removed → pass (the detach stops it); only the detach removed → pass (6:00). So the test
  guards the behaviour, and either line alone is enough. No code change; restored, tree clean.

## Result (written at 6:33, numbers brought up to date at 6:56)
- Working time, sleep left out: Phase 1 (UI bugs) 0:00–1:49, closed early when the app ran out of findings;
  Phase 2 (back end) 1:49–3:55; Phase 3 (Ask AI) 3:55–7:00. Started 2026-12-22 19:47:24 EST; the Mac slept
  10 h 11 min (01:14:09–11:25:45 on 12-23, from `pmset -g log`), which isn't counted. The screen was also locked
  from about 12:16 on 12-23, so the last checks ran in the background only.
- Commits on goal/session-2, on top of sign-and-edit (e41834c): 181 with this one (Phase 1: 27, Phase 2: 67,
  Phase 3: 87), each with a line in this ledger. Nothing pushed or merged.
- Tests: 316 at 1:46, 452 at 3:54, 632 at 6:56, 0 failures (77 s). 126 new test files in StitchTests/Session2, 50 of
  them for Ask AI. No test that existed before the session was changed or weakened.
- Flows on the final code: app-flow 24 PASS / 0 FAIL; ai-flow 53 PASS / 1 SKIP (focus in the question field: the window
  can't be key with the screen locked) / 0 FAIL; welcome-flow 10 PASS / 0 FAIL. Release build (6:22, clean): succeeded, hardened, no warnings
  from this session.
- Ask AI was reviewed four times, each by a fresh reviewer that saw only the code. Every finding was fixed, except
  two minor speed notes in the third review, which were partly done: What to do skips the field walk in a PDF with no
  fields, and paths written the same way skip the disk.
- Not verified (each said where it came up above): Ask AI's focus on ⌘7 (always SKIP while locked); Add to
  Calendar and Sign In in Terminal opening the real apps; a real nvm install of Claude Code; the Compare and
  Earlier menus open on screen; the flash ring change and the long-selection and long-question notices (build only); the Phase 1 To-Do right-click/VoiceOver
  change (build only); the reds judged by reading (L15, L8, L18, L23 part 2, L7, late-cancel discard, LibreOffice
  profile). The real `claude` CLI was never run on a document: every Ask AI check used a stand-in script.
- 6:34 welcome-flow on 1704e8a, first run since Phase 3 changed the document window: 10 PASS / 0 FAIL, as at 1:32. (My
  first read showed 1 PASS: this flow rewrites flow.txt after every check, so it has to be read once the app has
  quit, not as soon as the file appears.)
- 6:34 Guard test for What to do's ticked boxes: radio buttons count, unticked boxes don't, a ticked box under a white box isn't mentioned. AIFilledInTickedTests passed first run; mutation-checked (white-box rule on text fields only → FAIL, page 2 listed). Restored and rebuilt.
- 6:35 The answer's "what was sent" note didn't mention ticked boxes, which What to do is now told about (by page). It says "…filled in (not what's in them), on which pages boxes are ticked, and where you signed or initialed." AIDescribeTickedTests red (wording missing), green with the describe and filled-in tests (13).
- 6:36 CLAUDE.md's Layout line for AIPages now says it leaves out text under white boxes and builds What to do's done-list (`done`).
- 6:40 Fourth review (a fresh reviewer on the code since the third review, d48fa2f..f68c6db): one real finding.
  What to do's <filled_in> could name pages that weren't sent: AIPages.done filters by the chosen pages only, and
  prepare listed everything, so a long PDF over the send limit (or a page with no text) still had its field
  labels, ticked boxes and signature pages in the prompt while the note said those pages were left out. prepare
  now keeps only entries on pages in what was sent, and toldWhatsDone follows what's left.
  AIFilledInSentPagesTests red (6 failures: labels and "(p. 2)"/"(p. 4)" leaked, an empty list still sent),
  green with the filled-in and analysis tests (29); ai-flow PASS 53 / SKIP 1 / FAIL 0. The reviewer's
  other note (a signature under a white box is still reported by page) is left: only that one exists goes out,
  never what it says. Everything else it checked (page numbering, pages pending, isolation, the capture change,
  the flash ring, sameFile) it found sound.
- 6:43 Release rebuild on 3f3c3fe (into build/DerivedData; /Applications/Stitch.app untouched, its binary still dated Nov 16): BUILD SUCCEEDED, hardened (no get-task-allow); Stitch's own files show only the two deprecated toolTip reads from before the session.
- 6:46 Explain sent at most 4,000 characters of a selection without saying so, and could cut mid-word: select a
  long passage and the answer covered only its start, with no sign the rest wasn't read. AIAnalysis.explainPassage
  cuts between words (a single longer word where it must) and says whether it cut; Explain then shows "That's a
  long selection: Ask AI is explaining its first 4,000 characters", before asking, so a reason the ask can't
  start replaces it. AIExplainCapTests red against a stub (3 failures), green with the analysis tests (18);
  ai-flow PASS 53 / SKIP 1 / FAIL 0 (its Explain checks included). The toast itself is build-checked only.
- 6:48 Final checks on 31353ef (after the Explain fix): full suite 627 tests, 0 failures (77 s); app-flow 24 PASS / 0 FAIL; ai-flow 53 PASS / 1 SKIP / 0 FAIL. Result numbers updated.
- 6:49 Explain on a selection that's all under a white box said "Select some text in the PDF first", which is
  wrong: text was selected, it just can't be sent. AIAnalysis.explainRefusal now says "The selected text is under
  a white box, so Ask AI won't send it" (and still asks for a selection when there's none). AIExplainCoveredTests
  red against a stub (1 failure), green with the Explain and analysis tests (21); ai-flow PASS 53 / SKIP 1 / FAIL 0.
- 6:51 Final checks on f227172: full suite 630 tests, 0 failures (77 s); app-flow 24 PASS / 0 FAIL; ai-flow 53 PASS / 1 SKIP / 0 FAIL. Result numbers updated.
- 6:52 Release rebuild on a800a17 (into build/DerivedData only): BUILD SUCCEEDED, hardened, only the two deprecated toolTip warnings from before the session.
- 6:52 CLAUDE.md's Ask AI note: Explain's 4,000-character limit (cut between words, said aloud) and its white-box refusal.
- 6:52 Open, not changed: a question typed or pasted into Ask AI has no length cap (only the PDF's text has a budget). A huge paste makes Claude Code refuse the prompt, which comes back as the plain "too much text" message, so nothing breaks; capping it with a notice, as Explain now does, is a small follow-up. Left for lack of time to re-run every check before 7:00.
- 6:53 welcome-flow on 9f5f298 (same code as f227172): 10 PASS / 0 FAIL. All flows in the Result are now on the final code.
- 6:56 The open item from 6:52, done: a question typed or pasted into Ask AI is sent at most 4,000 characters, cut
  between words, with "That's a long question: Ask AI is sending its first 4,000 characters" (shown before asking,
  so a refusal replaces it). Explain and questions share one cut-between-words helper. AIQuestionCapTests red
  against a stub (3 failures), green with the Explain and analysis tests (23); ai-flow 53 PASS / 1 SKIP / 0 FAIL;
  full suite 632 tests, 0 failures; app-flow 24 PASS / 0 FAIL. The notice itself is build-checked only.
- 6:57 CLAUDE.md notes the question limit. Release rebuild on d0d7fab: BUILD SUCCEEDED, hardened, only the two deprecated toolTip warnings from before the session.
- 7:00 End of Phase 3 and of the session. Last checks on de156d9: full suite 632 tests, 0 failures (76 s); welcome-flow 10 PASS / 0 FAIL; ai-flow 53 PASS / 1 SKIP / 0 FAIL and app-flow 24 PASS / 0 FAIL on the same code (d0d7fab). Nothing pushed or merged.
