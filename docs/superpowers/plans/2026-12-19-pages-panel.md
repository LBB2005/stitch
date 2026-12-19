# Pages Panel Grid and Page Tools Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the document window's Pages panel a thumbnail grid that fills its width, and add an Edit mode that reorders, rotates, deletes, duplicates and extracts pages, all undoable and kept in Save Copy.

**Architecture:** `EditSession` gains a `PagePlan`: an ordered list of slots, each saying which original page it shows and how far it's turned. Text edits and moves stay keyed by original ("source") page and are applied to the original first. Then the plan is applied by a new MuPDF shim function, then form values and overlays, which are keyed by display page and remapped whenever the plan changes. `EditSession`'s methods that take a page number take *display* pages and convert to source pages internally. Values handed to the viewer carry display pages, and values stored carry source pages.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI, AppKit, PDFKit, MuPDF 1.28 via the C shim `Stitch/Engine/MuPDF/StitchMuPDF.{h,c}`, and XCTest hosted in the app.

**Spec:** `docs/PAGES-PANEL-PLAN.md`. Read it before any task. Section numbers below (§N) refer to it.

**One deviation from the spec, same behaviour:** §4 suggests adding a `slot: UUID` field to `Overlay` and `HistoryEntry`. This plan keeps their `page: Int` as a display page instead, and remaps it on every page action (Task 4). The outcome is the same (things follow their page, and vanish with a deleted page until Undo), with far fewer call sites changed.

**Before starting:** the `sign-and-edit` branch has a lot of uncommitted work (`PageItems`, onboarding, moves) that this plan builds on. Commit it first, so each task's commit holds only that task's changes.

## Global Constraints

- **The original is never written.** `SaveCopy` refuses the original's path, and outputs go through `OutputNaming.uniqueURL`.
- **MuPDF calls stay in the shim.** Every MuPDF call lives in the C shim inside `fz_try`/`fz_catch`, and new features are `smu_*` functions returning a status and a message.
- **Changes go through `EditSession`.** Panels call `DocumentWindowController` methods, never `EditSession` or `StitchPDFView` directly. Every change goes through `EditSession`, so History gets an entry, and one page action is one undo step.
- **UI rules:** system colours and SF Symbols only, and it must look right in light and dark.
- **The menu bar panel and its Arrange screen don't change.**
- **Deletes:** a PDF keeps at least one page, so Delete is disabled when every page is selected.
- **Grid:** at least 2 columns at the default sidebar width of 278 pt, with thumbnails filling their column.
- **Shortcuts:** ⌘L / ⌘R rotate only if nothing else uses them. `StitchApp.swift` uses ⇧⌘D, so check the menus for ⌘L and ⌘R.
- **Working copy vs save:** the working copy (`rebuildWorkingCopy`) applies text edits → moves → plan. `SaveCopy.render` applies text edits → moves → plan → form values → overlays → flatten.
- **Commands:** run them from the repo root. `scripts/test.sh -only-testing:StitchTests/<Class>` narrows the tests, and `scripts/build.sh` builds.

## Review Focus

1. **A form PDF after a reorder.** Fields still show, fill and save. The shim must keep `/AcroForm` (the Task 2 test).
2. **Typing into a field, then a page action.** The typed value is still there after the view refreshes, and after Undo of a delete (the Task 5 test `testTypedFormValueSurvivesDeleteAndUndo`).
3. **Edit Text on a duplicated or turned page.** The edit lands at the clicked spot and appears on every copy of that page (the Task 4 test).
4. **Deleting the current page, or the last one.** The view lands on a neighbour and doesn't crash. Delete is refused when every page is selected (Tasks 3 and 5).
5. **Extracting from a password-protected PDF.** The new file keeps the password, as saved copies do (the Task 6 test).

---

### Task 1: Thumbnail grid that fills the panel

**Files:**
- Modify: `Stitch/Document/Sidebar/PagesPanel.swift` (whole file)
- Modify: `Stitch/Document/Sidebar/SidebarView.swift:93-111` (`PanelScaffold`: add a hairline divider under the header)
- Modify: `Stitch/App/DocumentDemo.swift` (add the screen `document-pages-wide`)
- Modify: `CLAUDE.md` (the list of `winshot.sh` screens)

**Interfaces:**
- Produces:
  - `PageThumbnails.image(_ index: Int, width: CGFloat) -> NSImage?`, which renders at `width * 2`
  - `PagesPanel.columns(forWidth: CGFloat) -> Int`, static and pure: `max(1, Int((width - 28 + 12) / (100 + 12)))`
  - `PageThumb` takes `width: CGFloat`

- [ ] **Step 1: Write the failing test** in `StitchTests/SidebarTests.swift`:

```swift
func testPagesGridColumns() {
    XCTAssertEqual(PagesPanel.columns(forWidth: 278), 2)
    XCTAssertEqual(PagesPanel.columns(forWidth: 240), 2)
    XCTAssertEqual(PagesPanel.columns(forWidth: 400), 3)
    XCTAssertEqual(PagesPanel.columns(forWidth: 520), 4)
}
```

- [ ] **Step 2: Run** `scripts/test.sh -only-testing:StitchTests/SidebarTests/testPagesGridColumns`. Expected: FAIL (`columns` not defined).

- [ ] **Step 3: Implement the grid in `PagesPanel`.** Read the width with a `GeometryReader`. Use a `LazyVGrid` of `columns(forWidth:)` flexible columns, 12 pt apart, with 14 pt side padding and rows aligned to the top.
  - Each `PageThumb` is its column's width, with height `width * aspect`.
  - **Badges**, replacing the two caption lines (§1):
    - **page number:** a capsule at the bottom centre, 10 pt monospaced; accent colour when current
    - **to-do:** an orange `pencil.and.scribble` badge in the top-right corner, with `.help` set to the old `tag(open)` text
    - **changes:** a 6 pt dot in the top-left corner when `changes > 0`, with `.help` set to the "N changes" text
  - Keep the accessibility label and add the to-do text to it.
  - Keep the `ScrollViewReader` scrolling to `ui.currentPage`.

- [ ] **Step 4: Add the divider.** Put a `Divider()` after the header `HStack` in `PanelScaffold`, so every panel gets it.

- [ ] **Step 5: Run** `scripts/test.sh -only-testing:StitchTests/SidebarTests`. Expected: PASS.

- [ ] **Step 6: Add the `document-pages-wide` screen to `DocumentDemo`.** It's the same as `document`, with the sidebar width set to 460 (`DocumentSplitController.preferredWidth`) before the window opens, and set back after.

- [ ] **Step 7: Check the screenshots.** Run each:
  - `scripts/winshot.sh document light`
  - `scripts/winshot.sh document dark`
  - `scripts/winshot.sh document-pages-wide light`

  Read each PNG in `build/shots/`. Expected: 2 columns at the default width and 4 at the wide width, no wide blank margins, badges readable in both themes, and a divider under the header.

- [ ] **Step 8: Commit**

```bash
git add Stitch/Document/Sidebar/PagesPanel.swift Stitch/Document/Sidebar/SidebarView.swift Stitch/App/DocumentDemo.swift StitchTests/SidebarTests.swift CLAUDE.md
git commit -m "Pages panel: thumbnail grid that fills the sidebar, badges on thumbnails"
```

---

### Task 2: `PagePlan` model and the MuPDF shim that applies it

**Files:**
- Create: `Stitch/Engine/PagePlan.swift`
- Modify: `Stitch/Engine/MuPDF/StitchMuPDF.h`, `Stitch/Engine/MuPDF/StitchMuPDF.c`, `Stitch/Engine/MuPDF/MuPDFDocument.swift`
- Create: `StitchTests/PagePlanTests.swift`

**Interfaces:**
- Produces (`PagePlan.swift`, nonisolated, `Sendable`):

```swift
struct PageSlot: Hashable, Sendable, Identifiable { let id: UUID; let source: Int; var turn: Int }
struct PagePlan: Equatable, Sendable {
    var slots: [PageSlot]
    static func identity(pageCount: Int) -> PagePlan
    var isIdentity: Bool                                   // slots are 0..<n in order, every turn 0
    func index(of id: UUID) -> Int?
    func slot(at display: Int) -> PageSlot?
    func displayIndexes(ofSource source: Int) -> [Int]
    mutating func move(_ ids: Set<UUID>, to index: Int)   // index is in the plan *before* the move; moved slots keep their relative order
    mutating func rotate(_ ids: Set<UUID>, by degrees: Int) // ±90; turn stays in 0, 90, 180, 270
    @discardableResult mutating func delete(_ ids: Set<UUID>) -> Bool  // false and unchanged if it would leave no slots
    @discardableResult mutating func duplicate(_ ids: Set<UUID>) -> [UUID] // each copy right after its original; new ids; same source and turn
    func subset(_ ids: Set<UUID>) -> PagePlan              // display order kept
}
```

- Produces (shim): `int smu_apply_plan(smu_doc *doc, const int *sources, const int *turns, int count, char *err, int errlen);`
- Produces (Swift): `MuPDFDocument.apply(_ plan: PagePlan) throws`, which does nothing when `plan.isIdentity`.

- [ ] **Step 1: Write the failing tests** in `PagePlanTests`:
  - `testMoveKeepsRelativeOrder`: 5 pages; move slots of pages {1, 3} to index 0 → sources `[1, 3, 0, 2, 4]`.
  - `testMoveToEnd`: move {0} to index 5 → `[1, 2, 3, 4, 0]`.
  - `testRotateWraps`: rotate by −90 → turn 270; by 90 four times → 0.
  - `testDeleteRefusesLastPages`: deleting all ids returns false and the plan is unchanged.
  - `testDuplicatePlacesCopyAfterOriginal`: duplicate {1} → sources `[0, 1, 1, 2]`, a new id at index 2, same turn.
  - `testSubsetKeepsDisplayOrder` and `testDisplayIndexesOfSource` (with a duplicate, it returns both indexes).
  - `testIdentity`: `identity(3).isIdentity` is true; after a rotate it's false.

- [ ] **Step 2: Write the failing MuPDF tests**, also in `PagePlanTests`. Use `fx.textPDF(..., pages: 3, label:)`, `fx.formPDF` and `fx.linkedPDF`.
  - `testApplyPlanReordersRotatesDuplicates`: plan `[2, 0 (turn 90), 0]`. Save, reopen:
    - page count is 3
    - page 0's text contains the label of page 3
    - page 1's `pageInfo` rotation is 90
    - in PDFKit, `page(at:1)` and `page(at:2)` are different `pageRef` objects
  - `testApplyPlanKeepsFormFields`: on `fx.formPDF`, apply the reversed plan. Then `fields()` gives the same names as before, and `setField` succeeds.
  - `testApplyPlanKeepsOutlineToKeptPages`: on `fx.linkedPDF`, apply a plan dropping one page. Save, then PDFKit opens it with a non-nil `outlineRoot` if the source had one.

- [ ] **Step 3: Run** `scripts/test.sh -only-testing:StitchTests/PagePlanTests`. Expected: FAIL (types and functions not defined).

- [ ] **Step 4: Implement `PagePlan`.**

- [ ] **Step 5: Implement `smu_apply_plan` in the shim**, inside `fz_try`:
  1. Copy every entry of the old catalog except `Pages`.
  2. Make each duplicate a separate page object: deep-copy the page dictionary with `pdf_deep_copy_obj` / `pdf_add_object`, and give duplicated widget annotations new objects that keep the same `/Parent` field.
  3. Call `pdf_rearrange_pages(ctx, doc, count, list, PDF_CLEAN_STRUCTURE_KEEP)` with the list made of the duplicates' new indexes.
  4. Put back every old catalog entry the new catalog lacks (`/AcroForm`, `/PageLabels`, `/Metadata`, …).
  5. Set each page's `/Rotate` to `(old + turn) mod 360`.

  `pdf_rearrange_pages` lists a repeated page as the same object twice (`retainpage` in `source/pdf/pdf-clean-file.c`), which is why step 2 is needed. Then add the Swift wrapper, following `moveRegions`'s pattern with `call { }`.

- [ ] **Step 6: Run** `scripts/test.sh -only-testing:StitchTests/PagePlanTests`. Expected: PASS.

- [ ] **Step 7: Commit**

```bash
git add Stitch/Engine/PagePlan.swift Stitch/Engine/MuPDF StitchTests/PagePlanTests.swift
git commit -m "PagePlan, and a MuPDF shim that reorders, rotates, drops and duplicates pages"
```

---

### Task 3: Save Copy applies the plan

**Files:**
- Modify: `Stitch/Engine/SaveCopy.swift` (`Request`, `render`)
- Test: `StitchTests/SignEditTests.swift`

**Interfaces:**
- Consumes: `MuPDFDocument.apply(_:)` (Task 2).
- Produces: `SaveCopy.Request.plan: PagePlan?`, defaulting to `nil`, which means identity. `Overlay.page` in a request is a **display** page.

- [ ] **Step 1: Write the failing tests** in `SignEditTests`, using the existing `request(_:overlays:)` helper extended with a `plan:` parameter:
  - `testSavedCopyFollowsThePlan`: 3 labelled pages, plan `[2, 1, 0]`. The saved copy's page 0 text contains the label of page 3. `fx.digest(original)` is unchanged.
  - `testOverlayLandsOnItsDisplayPage`: plan `[1, 0]` and a text overlay "Moved note" on display page 0. In the saved copy, "Moved note" is on page 0, which shows source page 1's label.
  - `testFormValuesSurviveAPlan`: `fx.formPDF`, the reversed plan, and form values set. The re-read fields have the values.
  - `testExtractSubsetHasOnlyThosePages`: plan `subset` of 2 of 3 slots → saved page count is 2.

- [ ] **Step 2: Run** `scripts/test.sh -only-testing:StitchTests/SignEditTests`. Expected: the new tests FAIL.

- [ ] **Step 3: Implement.** In `render`, insert `if let plan = r.plan { try doc.apply(plan) }` after `PageItems.apply` and before the form values.

- [ ] **Step 4: Run** the same command. Expected: PASS, including every existing test.

- [ ] **Step 5: Commit**

```bash
git add Stitch/Engine/SaveCopy.swift StitchTests/SignEditTests.swift
git commit -m "Save Copy applies the page plan before form values and overlays"
```

---

### Task 4: The session owns the plan: page actions, undo, history, display ↔ source

**Files:**
- Modify: `Stitch/Document/EditSession.swift`
- Modify: `Stitch/Engine/HistoryLog.swift` (`Kind.pages`, remapping pages)
- Modify: `Stitch/Document/Sidebar/HistoryPanel.swift` (the symbol `rectangle.stack` for `.pages`)
- Test: `StitchTests/PagePlanTests.swift` (session tests in a second `XCTestCase`, `PageActionTests`)

**Interfaces:**
- Consumes: `PagePlan` (Task 2), `SaveCopy.Request.plan` (Task 3).
- Produces (`EditSession`):
  - `private(set) var plan: PagePlan`
  - `let sourcePageCount: Int`
  - `var pageCount: Int { plan.slots.count }`, replacing the stored `let`
  - `func movePages(_ ids: Set<UUID>, to index: Int)`
  - `func rotatePages(_ ids: Set<UUID>, by degrees: Int)`
  - `@discardableResult func deletePages(_ ids: Set<UUID>) -> [Overlay]`, which returns the overlays removed with them
  - `@discardableResult func duplicatePages(_ ids: Set<UUID>) -> [UUID]`
  - `func extractRequest(_ ids: Set<UUID>, folder: URL, base: String) -> SaveCopy.Request`
  - `var onPagesChanged: ((URL) -> Void)?`, called with the new working copy after a plan change; the viewer swaps the whole document
  - `onWorkingCopyChanged` now passes **display** pages: every display index whose slot's source changed
- Produces (`HistoryLog`):
  - `HistoryEntry.Kind.pages`
  - `mutating func remapPages(_ map: (Int) -> Int?)`, where nil clears an entry's `page`

**Rules** (§4, §6):
- **Display vs source pages.** These methods take *display* pages and look up `plan.slot(at:)!.source` internally: `blocks(onPage:)`, `items(onPage:)`, `pageInfo(_:)`, `editTarget(at:page:)`, `item(at:page:)`.
  - `TextBlock`, `PageItem` and `TextEdit` values they return have `page` set to the display page asked for.
  - `move(_:by:)`, `delete(_:)`, `commitText`, `commitTexts` and `setMoves` convert an incoming display page back to its source before storing. Stored `textEdits` and `moves` always hold source pages.
  - Caches stay keyed by source page.
  - A turned slot needs no extra conversion: every caller goes through PDF user space (`info.toUserSpace` / `info.toDisplay` of the *source* page), and /Rotate doesn't change user space.
- **Overlays** keep `page` as a display page. Each page action:
  1. records each overlay's slot id
  2. applies the plan change
  3. sets each overlay's `page` from `plan.index(of:)`, or removes it when its slot is gone
  4. remaps History pages the same way
  5. registers one undo that restores the previous plan, overlays and History pages, and whose redo re-applies them
  6. calls `changed(..., kind: .pages, page: firstAffectedDisplayPage)`
- **History summaries** (§7), worked out from the display numbers *before* the change:
  - "Moved page 5 to 2", "Moved 3 pages"
  - "Rotated page 4 right", "Rotated 2 pages left"
  - "Deleted page 3", "Deleted 2 pages"
  - "Duplicated page 4", "Duplicated 2 pages"

  Action names: "Move Pages", "Rotate", "Delete Pages", "Duplicate Pages".
- **`rebuildWorkingCopy`** applies `plan` after `PageItems.apply`. `saveRequest` passes `plan`.

- [ ] **Step 1: Write the failing tests** in `PageActionTests`, using a 3-page `fx.textPDF` and grouping undo by hand as `testOverlaysUndoAndRedo` does:
  - `testOverlayFollowsItsPage`: an overlay on page 0; move slot 0 to the end → `overlays[0].page == 2`.
  - `testDeleteRemovesOverlayAndUndoRestoresIt`: delete page 1 holding an overlay → overlays are empty and `pageCount == 2`. Undo → the overlay is back on page 1 and `pageCount == 3`. Redo → gone again.
  - `testDeleteRefusesEveryPage`: `deletePages(all)` → no change and no History entry.
  - `testPageActionIsOneHistoryEntry`: rotate two pages → `history.entries.last?.summary == "Rotated 2 pages right"` and the kind is `.pages`. `hasUnsavedChanges` is true.
  - `testBlocksUseDisplayPages`: plan `[2, 0, 1]` via `movePages`. `blocks(onPage: 0).first?.text` contains page 3's label, and the block's `page == 0`.
  - `testTextEditOnDuplicateAppearsOnEveryCopy` (async, like `testTextEditRebuildsWorkingCopyAndUndoRestoresIt`): duplicate page 0, then commit a text edit via the block from `blocks(onPage: 1)`. After the rebuild, the working copy's pages 0 and 1 both contain the new text.
  - `testTextEditOnTurnedPageLandsInPlace` (async): rotate page 0 by 90, then edit its first block. Save → in the saved copy, the new text's user-space rect has the same centre as the original block's, within 2 pt.
  - `testHistoryPagesFollowMoves`: add an overlay on page 2 (a History entry for page 2), then move that slot to index 0 → that entry's `page == 0`.

- [ ] **Step 2: Run** `scripts/test.sh -only-testing:StitchTests/PageActionTests`. Expected: FAIL.

- [ ] **Step 3: Implement the plan state, page actions and undo** in `EditSession` and `HistoryLog`, per the rules above.

- [ ] **Step 4: Implement the display ↔ source mapping** at the session boundary. Update `TextEdit`/`PageMove` storage conversion and `rebuildWorkingCopy`.

- [ ] **Step 5: Run** `scripts/test.sh`. Expected: PASS. This is the full suite, because `pageCount` and the mapping touch existing tests.

- [ ] **Step 6: Commit**

```bash
git add Stitch/Document/EditSession.swift Stitch/Engine/HistoryLog.swift Stitch/Document/Sidebar/HistoryPanel.swift StitchTests/PagePlanTests.swift
git commit -m "EditSession: page actions with undo and History; display pages at its boundary"
```

---

### Task 5: The window applies page changes: view swap, form values, thumbnails, controller actions

**Files:**
- Modify: `Stitch/Document/DocumentWindowController.swift` (the `onPagesChanged` wiring near `:188`, `currentForm`, a running map of form values)
- Modify: `Stitch/Document/PDFCanvas.swift` (`show(_:keepPosition:)` keeps position by page index passed in; `replacePages` unchanged)
- Modify: `Stitch/Document/Sidebar/PagesPanel.swift` (`PageThumbnails` keyed by slot id)
- Modify: `Stitch/Document/Sidebar/DocumentWindowController+Sidebar.swift` (page actions for the panel)

**Interfaces:**
- Consumes: the `EditSession` page actions and `onPagesChanged` (Task 4).
- Produces (`DocumentWindowController`):
  - `func movePages(_ ids: Set<UUID>, to index: Int)`
  - `func rotatePages(_ ids: Set<UUID>, by degrees: Int)`
  - `func deletePages(_ ids: Set<UUID>)`
  - `func duplicatePages(_ ids: Set<UUID>)`
  - `func extractPages(_ ids: Set<UUID>)` (Task 6)
- Produces (`PageThumbnails`): `image(slot: UUID, index: Int, width: CGFloat)` and `invalidate(slots: Set<UUID>)`.

- [ ] **Step 1: Write the failing test** `testTypedFormValueSurvivesDeleteAndUndo` in `PageActionTests`. Build a `DocumentWindowController` on `fx.formPDF` the way existing hosted tests open a document (see `DocumentDemo`'s form screen), and set a text widget's value on page 0.
  1. `deletePages([slot 0])`, then undo.
  2. Wait for `onPagesChanged`.
  3. `currentForm()[name]` equals the typed value.

  If hosting a window controller in a test isn't practical, add this as a step in the Task 7 demo flow instead and note it there.

- [ ] **Step 2: Run** it. Expected: FAIL.

- [ ] **Step 3: Wire `onPagesChanged`.**
  1. Harvest `currentForm()` into a running `typedForm: [String: String]` (updated on every harvest, never cleared by a swap).
  2. Remember the current page's slot id.
  3. Open the new working copy and call `pdfView.show(doc, keepPosition: false)`.
  4. Apply `typedForm` with `FormBridge.apply` to every page.
  5. Go to that slot's new index, or the nearest neighbour if it was deleted.
  6. Invalidate all thumbnails and call `refreshTodo()` and `syncOverlays`.

  Saves use `typedForm` merged with `currentForm()`.

- [ ] **Step 4: Key `PageThumbnails` by slot id,** and update `onWorkingCopyChanged` and `overlaysChangedForSidebar` to invalidate by slot.

- [ ] **Step 5: Add the four controller actions.** Each calls the session. `deletePages` shows a toast when overlays went with the page or pages: "Deleted page 3 and its signature. ⌘Z to undo."; with several, "…and 2 signatures/text boxes…" worded naturally.

- [ ] **Step 6: Run** `scripts/test.sh`. Expected: PASS.

- [ ] **Step 7: Commit**

```bash
git add Stitch/Document Stitch/Document/Sidebar StitchTests
git commit -m "Document window swaps in rearranged pages, keeping typed form values and position"
```

---

### Task 6: Extract to a new PDF

**Files:**
- Modify: `Stitch/Document/Sidebar/DocumentWindowController+Sidebar.swift` (`extractPages`)
- Modify: `Stitch/Engine/OutputNaming.swift` (`extractBaseName`)
- Test: `StitchTests/SignEditTests.swift`, `StitchTests/StorageTests.swift`

**Interfaces:**
- Consumes: `EditSession.extractRequest` (Task 4), `SaveCopy.run`, `DocumentController.open(_:)`.
- Produces: `OutputNaming.extractBaseName(original: URL, displayPages: [Int]) -> String`, with 0-based input:
  - `[2]` → `"Lease (page 3)"`
  - `[2, 3, 4]` → `"Lease (pages 3–5)"` (en dash)
  - `[0, 2]` → `"Lease (2 pages)"`

- [ ] **Step 1: Write the failing tests:**
  - `testExtractBaseName`: the three cases above.
  - `testExtractNeverUsesTheOriginalPath`: an extract request with `exactDestination` set to the original throws `wouldReplaceOriginal`.
  - `testExtractOfProtectedPDFKeepsPassword`: on a password PDF (copy the setup of `testPasswordProtectedNeedsThePassword`), opening the extracted file without the password throws `needsPassword`.

- [ ] **Step 2: Run** `scripts/test.sh -only-testing:StitchTests/StorageTests -only-testing:StitchTests/SignEditTests`. Expected: FAIL.

- [ ] **Step 3: Implement.**
  - `extractRequest` builds a request with:
    - `plan.subset(ids)`
    - only the overlays on those slots, with `page` remapped to the subset's indexes
    - all `textEdits`/`moves`/`formValues`
    - `exactDestination` = `OutputNaming.uniqueURL(in: prefs.saveFolder, base:, ext: "pdf")`
  - `extractPages` runs it in `Task.detached`, then opens the result with `documents?.open(url)` and shows `showToast("Extracted to <folder name>", reveal: url)`.
  - It isn't a document change: no History entry, no unsaved flag.

- [ ] **Step 4: Run** the same command. Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Stitch/Engine/OutputNaming.swift Stitch/Document/Sidebar StitchTests
git commit -m "Extract selected pages to a new PDF in the save folder, opened in a new tab"
```

---

### Task 7: Edit mode UI: select, drag to reorder, action bar, keyboard, right-click

**Files:**
- Modify: `Stitch/Document/DocumentWindowController.swift` (`DocumentUI`)
- Modify: `Stitch/Document/Sidebar/PagesPanel.swift`
- Create: `Stitch/Document/Sidebar/PageSelection.swift` (pure selection logic)
- Modify: `Stitch/App/DocumentDemo.swift` (`document-pages-edit` screen; page-tool steps in `app-flow`)
- Modify: `Stitch/App/StitchApp.swift` (⌘L / ⌘R menu items, if free)
- Modify: `CLAUDE.md` (screens list), `docs/SPEC.md` (Part 2: page tools now in), `docs/SIGN-AND-EDIT-PLAN.md` (mark "Page tools" done)
- Test: `StitchTests/SidebarTests.swift`

**Interfaces:**
- Consumes: the controller page actions (Tasks 5 and 6), `PageThumbnails` by slot.
- Produces:
  - `DocumentUI.editingPages: Bool` and `DocumentUI.pageSelection: Set<UUID>`
  - `PageSelection.click(_ id: UUID, in order: [UUID], current: Set<UUID>, anchor: UUID?, command: Bool, shift: Bool) -> (selection: Set<UUID>, anchor: UUID?)`

- [ ] **Step 1: Write the failing tests** (`SidebarTests`):
  - `testPageSelectionPlainClickSelectsOne`
  - `testPageSelectionCommandToggles`
  - `testPageSelectionShiftSelectsRangeFromAnchor`

  Use an order of 5 ids. The expected sets are exact: e.g. shift-click from anchor index 1 to index 3 → ids at 1, 2, 3.

- [ ] **Step 2: Run** `scripts/test.sh -only-testing:StitchTests/SidebarTests`. Expected: FAIL.

- [ ] **Step 3: Implement `PageSelection`.**

- [ ] **Step 4: Build the Edit mode UI** (§2):
  - **Header:** an "Edit"/"Done" plain button at the right of the header, after the page count. Escape ends editing (`.onExitCommand`).
  - **Selection:** a checkmark badge and an accent fill on selected thumbnails. A click also goes to the page.
  - **Drag to reorder:** use `.onDrag`/`.onDrop` with a blue insertion line between tiles, copying the look of `ArrangeView`'s `TileDropDelegate`. Don't change `ArrangeView` itself. Dragging an unselected page drags just that page; dragging a selected one drags the selection. Dragged pages fade to 0.4. On drop, call `movePages`.
  - **Action bar:** pinned to the bottom of the panel, with a hairline above. Its buttons, in order:
    - Rotate Left (`rotate.left`)
    - Rotate Right (`rotate.right`)
    - Duplicate (`plus.square.on.square`)
    - Extract (`square.and.arrow.up.on.square` plus the text "Extract")
    - Delete (`trash`)

    Each has `.help` text. All are disabled with no selection; Delete is also disabled when the selection is every page. The grid gets bottom inset so the bar never covers the last row.
  - **Keyboard:** Delete/⌫ deletes the selection and ⌘A selects all, both while editing. ⌘L/⌘R rotate (Page menu items in `StitchApp.swift`) if a menu search shows them free; otherwise leave them out and say so in the commit message.
  - **Right-click** on any thumbnail, editing or not: Rotate Left, Rotate Right, Duplicate, Extract…, Delete. It acts on the selection if the page is in it, otherwise on that page.
  - **Exiting** clears the selection.

- [ ] **Step 5: Add the screenshot and demo flow.**
  - Add the `document-pages-edit` screen: Edit mode with pages 2–3 selected.
  - Add `app-flow` steps: reorder, rotate, duplicate, delete with undo, and extract (opens a tab); then Save Copy. Check the saved page order and count, and write PASS/FAIL lines.

- [ ] **Step 6: Verify.**
  - Run `scripts/test.sh`. Expected: PASS.
  - Run `scripts/winshot.sh document-pages-edit light` and the same with `dark`. Read the PNGs. Expected: the selection is visible, the action bar is inside the panel, and nothing is clipped.
  - Run `scripts/build.sh && open build/DerivedData/Build/Products/Debug/Stitch.app --args -StitchDemo app-flow -saveFolder /tmp/stitch-flow`, then read `/tmp/stitch-flow/flow.txt`. Expected: every line PASS.

- [ ] **Step 7: Commit**

```bash
git add Stitch StitchTests CLAUDE.md docs/SPEC.md docs/SIGN-AND-EDIT-PLAN.md
git commit -m "Pages panel Edit mode: select, drag to reorder, rotate, duplicate, extract, delete"
```
