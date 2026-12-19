# Pages panel: thumbnail grid and page tools

Design agreed with Liam on 2026-12-19. Builds on the icon-rail sidebar (`docs/ICON-RAIL-PLAN.md`) and is the "Page tools" item from `docs/SIGN-AND-EDIT-PLAN.md` → Later versions.

## Why

The Pages panel looks wrong. The thumbnails are a fixed 92 pt wide in a sidebar that's 278 pt or wider (up to 520 pt), so most of the panel is blank space beside the pages. Liam also wants to change the PDF's pages from there: an **Edit** button that lets him drag pages into a new order, rotate, delete, duplicate and extract them.

## Goals

1. Thumbnails fill the panel's width at any sidebar width. No wide blank margins.
2. An **Edit** button in the Pages header turns on page editing. While it's on, Liam can:
   - **reorder** pages by dragging
   - **rotate** them left or right
   - **delete** them
   - **duplicate** them
   - **extract** the selected pages to a new PDF that opens in a new tab
3. Every page change goes through `EditSession`, so it gets a History entry, undoes with ⌘Z, marks the tab as having unsaved changes, and is in Save Copy.
4. Signatures, text boxes, text edits, moved items and to-dos stay attached to the page they were made on, wherever that page ends up.

## Non-goals (for now)

- Inserting pages from another file. The Combine panel already merges files.
- Splitting one PDF into several.
- Changing the menu bar panel's Arrange screen. Its look and behaviour stay as they are (`CLAUDE.md`).

## Anti-goals (a failure even if it technically works)

- The original file is ever written to. Opening never writes, Save always makes a new file, and `SaveCopy` refuses the original's path. All of that stays true.
- Quality drifts with each page action: text redrawn again and again, or edits baked in early so they can no longer be adjusted.
- A signature or text box ends up on the wrong page after a reorder, or survives on a page that was deleted.
- History shows changes that Undo can't take back, or Undo leaves History out of step.

## Constraints (from the codebase)

- `EditSession` is the single source of truth. Panels call `DocumentWindowController` methods, never `EditSession` or `StitchPDFView` directly.
- The viewer shows a working copy that is rebuilt from the untouched original (`rebuildWorkingCopy`). Save Copy also re-applies everything to the original afresh (`SaveCopy.render`).
- Today everything is keyed by page index into the original: `TextEdit.page`, `PageMove.page`, `Overlay.page`, `TodoItem.page`, `HistoryEntry.page`. `EditSession.pageCount` is a `let`.
- Every MuPDF call lives in the C shim inside `fz_try`/`fz_catch`. A new feature is a new `smu_*` function returning a status and a message.
- MuPDF structured text (text blocks, `PageInfo`) is in display space: rotated, y down. PDFKit and overlays are in PDF user space (`PageGeometry`).
- Swift 6 strict concurrency, system colours and SF Symbols only, and it must look right in light and dark.

## Approaches considered

**A. A page list, applied last (chosen).** The session keeps a `PagePlan`: an ordered list of slots, each saying which original page it shows and how far it's turned. Every rebuild and every save applies the text edits and moves to the original as now, then applies the plan (reorder, rotate, drop, duplicate), then form values and overlays.
- Edits keep their original page numbers, so they never need renumbering.
- Save still starts from the untouched original.
- Extract is the same render with a subset of the plan.
- Undo is a snapshot of the plan.
- Trade-off: a duplicated page is a true copy, so a text edit to its *existing* text appears on every copy. Overlays (signatures, text boxes) are per copy.

**B. Bake on each page action.** Each page action folds all edits so far into a new base file, then rearranges that.
- Simpler.
- But earlier text edits stop being adjustable, quality drifts with each action, and it breaks the "rebuilt from the untouched original" rule the rest of Stitch relies on.

**C. Renumber everything on each action.** Keep all state in current page numbers and rewrite every stored index on each change.
- Dropped: text edits and moves have to be applied to the original, whose page numbers don't change, so they'd still need a mapping back. That is approach A with more bookkeeping.

Liam picked **A**.

## Design

### 1. The thumbnail grid (`PagesPanel`)

- A `LazyVGrid` of adaptive columns, not a fixed-width `LazyVStack`. Minimum thumbnail width is about 100 pt, with 12 pt between columns and 14 pt padding at the sides. That gives 2 columns at the default 278 pt and 3–4 at wider widths.
- Each thumbnail is as wide as its column. Its height comes from the page's aspect ratio (`PageThumbnails.aspect`), so a landscape page is shorter.
- Rows align to the top, so mixed portrait and landscape pages in a row don't stagger.
- Thumbnails render at the column width × 2 for Retina, not at the fixed `PageThumbnails.width`.
- **Badges on the thumbnail**, replacing the caption lines underneath, so every row is evenly spaced:
  - **page number:** a small capsule at the bottom centre; accent colour when it's the current page
  - **to-do:** an orange `pencil.and.scribble` badge in the top-right corner, with a tooltip ("Sign here", "Initials to do", "3 to fill in") and an accessibility label
  - **changes:** a small dot in the top-left corner when the page has changes; the count goes in its tooltip and accessibility label
- The current page keeps its accent outline.
- A hairline divider under the "Pages · 17 pages · Edit" header. Thumbnails no longer look cut off as they scroll under it.
- It still scrolls to keep the current page in view.

### 2. Edit mode

- **Turning it on and off:**
  - An **Edit** button at the right of the Pages header (plain text button, like Finder's sidebar "Edit"). It changes to **Done** while editing.
  - Escape also ends editing.
  - The state lives in `DocumentUI`, so switching panels and back keeps it.
- **Selecting pages:**
  - Click selects one page and also shows it in the main view.
  - ⌘-click adds or removes a page; ⇧-click selects a range; ⌘A selects all.
  - Selected pages get a checkmark badge and an accent fill behind the thumbnail.
- **Reordering:** drag a page, or several selected pages, to a new position. A blue insertion line shows where they'll land, in the same look as the Arrange grid (`ArrangeView` / `TileDropDelegate`). The page or pages you're dragging fade while you drag them.
- **The action bar at the bottom of the panel** (only while editing, acting on the selection):
  - Rotate Left `rotate.left` and Rotate Right `rotate.right`
  - Duplicate `plus.square.on.square`
  - Extract `square.and.arrow.up.on.square`, labelled "Extract"
  - Delete `trash`
  - The buttons are disabled with no selection. Delete is also disabled when every page is selected, because a PDF needs at least one page.
- **Keyboard:** Delete or ⌫ deletes the selection. My call: ⌘L and ⌘R rotate, matching Preview; check they're free before taking them.
- **Outside Edit mode**, clicking a thumbnail goes to that page, as now. *My call:* right-clicking a thumbnail opens a menu with the same actions in either mode, which is cheap and normal for macOS.

### 3. The model: `PagePlan` (new, `Stitch/Engine/PagePlan.swift`)

Pure, nonisolated and unit-tested, like `AutoFill` and `TextLayout`.

```swift
struct PageSlot: Hashable, Sendable, Identifiable {
    let id: UUID          // stable across moves; a duplicate gets a new id
    let source: Int       // page index in the original
    var turn: Int         // extra clockwise rotation: 0, 90, 180, 270
}
struct PagePlan: Equatable, Sendable {
    var slots: [PageSlot]                 // display order
    static func identity(pageCount: Int) -> PagePlan
    var isIdentity: Bool
    mutating func move(_ ids: Set<UUID>, to index: Int)
    mutating func rotate(_ ids: Set<UUID>, by degrees: Int)   // ±90
    mutating func delete(_ ids: Set<UUID>)                     // refuses to delete every slot
    mutating func duplicate(_ ids: Set<UUID>) -> [UUID]        // copies go right after each original
    func displayIndex(of id: UUID) -> Int?
    func subset(_ ids: Set<UUID>) -> PagePlan                  // for Extract, keeps display order
}
```

`EditSession.pageCount` becomes `plan.slots.count`. The original's page count is kept separately as `sourcePageCount`.

### 4. What each kind of change is keyed by

| Thing | Keyed by | When pages change |
|---|---|---|
| `TextEdit`, `PageMove` | **source** page (unchanged) | Nothing. They're applied to the original before the plan. A duplicate shows them on every copy. |
| `Overlay` (signatures, initials, text boxes) | **slot id**: add `slot: UUID` to `Overlay`, and derive `page` from the plan | Follows its slot. When its slot is deleted it is removed too, and Undo brings it back. A duplicate does *not* copy overlays. |
| `TodoItem` | display page, recomputed | Already recomputed from the viewer's pages (`DocumentWindowController+Sidebar`, `TodoFinder.find`), so it follows the working copy. |
| `HistoryEntry.page` | slot id (add `slot: UUID?`) | Clicking an old entry goes to where that page is now. If that page was deleted, the entry shows no page. |
| Form values | field name | Unaffected. On a duplicated page the copies' fields share the field, so they show the same value (normal PDF behaviour). |

`Overlay.rotation` (the page's /Rotate when it was placed) stays as recorded. When the page is turned, the overlay turns with the page content, which is right because it is stuck to the page. The viewer's upright drawing must use the slot's current total rotation (source /Rotate + `turn`) wherever it uses the page's rotation now.

### 5. Applying the plan (MuPDF)

- **New shim function:** `smu_apply_plan(doc, const int *sources, const int *turns, int count, err, errlen)`. It:
  - rebuilds the page tree in slot order
  - makes each duplicate a real separate page object, not the same object listed twice
  - adds `turn` to each page's /Rotate (mod 360)
  - keeps outlines and links pointing at the right pages where MuPDF can, and drops those that point at deleted pages
- **What `pdf_rearrange_pages` does in the pinned 1.28 (`source/pdf/pdf-clean-file.c`):**
  - `retainpage` lists a repeated page as the *same* object twice, so the shim must deep-copy each duplicate's page dictionary itself. Check whether `pdf_graft_page` into the same document returns shared objects before relying on it.
  - It rebuilds the catalog keeping only `Pages`, `StructTreeRoot`, `Outlines`, `OCProperties` and named `Dests`. It drops `/AcroForm`, `/PageLabels`, `/Metadata` and the rest, so the shim must save the old catalog's other entries and put them back. Without `/AcroForm`, form filling (step 4) and the viewer's form fields break.
- Swift wrapper: `MuPDFDocument.apply(_ plan: PagePlan)`.
- **Order in `SaveCopy.render`** (the working copy, `rebuildWorkingCopy`, does steps 1–3 only, as now: form values live in PDFKit and the viewer draws overlays on top):
  1. text edits
  2. moves
  3. **plan** (skipped when `isIdentity`)
  4. form values
  5. overlays, by display page
  6. flatten
- `SaveCopy.Request` gains `plan`.
- `StampRenderer.apply(overlays…)` needs each overlay's display page, resolved from the plan before the request is built.

### 6. The viewer and Edit Text / Edit PDF

- **After a page change**, the working copy has a different page order or count, so the viewer swaps in the whole document (`StitchPDFView.show(_:keepPosition:)`), not `replacePages`. It keeps the current page where it can by following its slot id. Rebuilds after text edits keep using `replacePages`; map the changed source pages to the display pages that show them (several, for duplicates).
- **Typed form values must survive whole-document swaps.** They live only in the PDFKit document. Before each swap, harvest them into the session's `formValues`, then re-apply them to the new document (`FormBridge.apply`). Keep a running map, so a value typed on a page that is deleted and then brought back by Undo isn't lost.
- **Edit Text and Edit PDF** look up text blocks, page items and `PageInfo` from `layoutDoc`, which is the *original*, by source page. Every call that passes a viewer page index (`blocks(onPage:)`, `items(onPage:)`, `editTarget(at:page:)`, `item(at:page:)`, `pageInfo`) must map display → source first. The same goes for `refreshTodo` (`DocumentWindowController+Sidebar`) and the Find panel, which pass viewer page numbers to `pageInfo` and `blocks(onPage:)`.
- **Rotated slots** are the delicate case. MuPDF's display space depends on /Rotate, and a turned slot's /Rotate differs from the original's. Points must be converted through PDF user space (which /Rotate doesn't change): viewer point → user space → the *source* page's display space. Then a text edit made on a turned page lands in the right place. This needs its own test.

### 7. Undo, History and unsaved changes

- **Each page action is one undo step and one History entry,** through the existing `changed`/`batch` path, with a new `HistoryEntry.Kind.pages` (SF Symbol `rectangle.stack`). Summaries:
  - "Moved page 5 to 2", or "Moved 3 pages"
  - "Rotated page 4 right", or "Rotated 2 pages left"
  - "Deleted page 3", or "Deleted 2 pages"
  - "Duplicated page 4"
- **Undo snapshots** the plan, plus the overlays a delete removed. Redo re-applies them.
- A page action counts as an unsaved change. Extract doesn't (it doesn't change this document).
- **Deleting a page that has signatures or text boxes on it** removes them with it. A toast says so: "Deleted page 3 and its signature. ⌘Z to undo." No confirmation dialog; Undo is the safety net. *(My call.)*

### 8. Extract

- Renders `SaveCopy.render` with `plan.subset(selection)`, plus the overlays on those slots, the form values, and the text edits and moves for their source pages.
- Writes to Stitch's save folder (`prefs.saveFolder`, the same place the Combine panel writes merged PDFs) through `OutputNaming.uniqueURL`.
- Named `<name> (page 3).pdf` or `<name> (pages 3–5).pdf`; for a non-contiguous selection, `<name> (3 pages).pdf`.
- Opens in a new tab (`DocumentController.open`), as Combine does with a merged PDF.
- A toast says where it went, with Reveal.
- Refuses the original's path, as Save Copy does.

### 9. Thumbnails cache

`PageThumbnails` is keyed by slot id, not index, so a reorder doesn't redraw every thumbnail. A rotate or delete invalidates only the affected slots; a rebuild after a text edit invalidates the slots showing those source pages.

## Tests

- **`PagePlanTests`** (new): move, including several pages and to the end; rotate wrapping at 360; delete refusing the last page; duplicate placement and new ids; `subset` order; display ↔ source mapping.
- **`SignEditTests`:**
  - a saved copy with a plan has the right page order, page count and /Rotate
  - an overlay on a moved page is stamped on the right page
  - an overlay on a deleted page is gone
  - a duplicate is a separate page object
  - the original is unchanged byte for byte
- **A text edit on a turned page:** it lands at the same spot in the saved copy as on an unturned page.
- **Undo/redo of each action** restores the plan, the overlays and History's cursor.
- **Extract** writes a new file with only those pages and never the original's path.
- **Screenshots:** extend `scripts/winshot.sh` with `document-pages` (grid at the default and a wide width) and `document-pages-edit` (Edit mode with a selection and the action bar), in light and dark.
- **Demo flow:** add steps to `-StitchDemo app-flow` that reorder, rotate, delete, duplicate and extract, then save and check the result, writing PASS/FAIL lines like the existing flow.

## Left to the builder

- The exact column minimum, spacing and badge sizes, within "fills the width, evenly spaced, at least 2 columns at 278 pt".
- Whether the action bar sits in the panel or replaces the selection card area. It must not cover the last row.
- How `smu_apply_plan` is built inside MuPDF (rearrange or graft), as long as duplicates are separate pages and outlines survive where possible.
- Animation: a snappy move when pages reorder, none during drag.

## Risks

- **Mapping display ↔ source on turned pages** (section 6) is the most likely source of bugs. Write its test first.
- **The shim's catalog and duplicate handling** (section 5): losing `/AcroForm` or sharing page objects would break forms or duplicates. Test both: a form PDF still fills after a reorder, and a duplicate is a separate object.
- **Whole-document swaps** on every page action could feel slow on very large PDFs. If they do, skip the rebuild for reorder-only changes by reordering PDFKit's pages in place, and keep the MuPDF rebuild for save.
