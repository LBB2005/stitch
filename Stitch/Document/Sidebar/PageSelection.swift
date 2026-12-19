import Foundation

/// The Pages panel's Edit mode selection, by slot id: what a click, ⌘-click or ⇧-click selects (as in Finder),
/// what a right-click or drag acts on, and where a drop lands. Pure, so it's unit-tested.
enum PageSelection {
    /// The selection after clicking `id`. A plain click selects just that page; ⌘ adds or removes it; ⇧ selects
    /// the pages from the anchor to it (⌘⇧ adds them to what's selected). The anchor is the last page clicked
    /// without ⇧, so ⇧-clicking again changes the range from the same place.
    static func click(_ id: UUID, in order: [UUID], current: Set<UUID>, anchor: UUID?, command: Bool,
                      shift: Bool) -> (selection: Set<UUID>, anchor: UUID?) {
        if shift, let anchor, let from = order.firstIndex(of: anchor), let to = order.firstIndex(of: id) {
            let range = Set(order[min(from, to)...max(from, to)])
            return (command ? current.union(range) : range, anchor)
        }
        if command {
            return (current.symmetricDifference([id]), id)
        }
        return ([id], id)
    }

    /// What a right-click or a drag on `id` acts on: the selection if the page is in it, otherwise that page.
    static func targets(_ id: UUID, selection: Set<UUID>) -> Set<UUID> {
        selection.contains(id) ? selection : [id]
    }

    /// Delete needs something selected and at least one page left over: a PDF can't have no pages.
    static func canDelete(_ ids: Set<UUID>, of order: [UUID]) -> Bool {
        !ids.isEmpty && order.contains { !ids.contains($0) }
    }

    /// The position a drop before (or after) `target` lands at, counted in `order` as it is before the move
    /// (`PagePlan.move`); nil when the target isn't a page.
    static func dropIndex(onto target: UUID, before: Bool, in order: [UUID]) -> Int? {
        order.firstIndex(of: target).map { before ? $0 : $0 + 1 }
    }
}
