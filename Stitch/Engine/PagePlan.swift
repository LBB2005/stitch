import Foundation

/// One page as the person arranged it: which page of the original it shows, and how far it's turned.
struct PageSlot: Hashable, Sendable, Identifiable {
    /// Stable across moves; a duplicate gets a new id.
    let id: UUID
    /// Page index in the original.
    let source: Int
    /// Extra clockwise rotation on top of the page's own: 0, 90, 180 or 270.
    var turn: Int

    init(id: UUID = UUID(), source: Int, turn: Int = 0) {
        self.id = id
        self.source = source
        self.turn = turn
    }
}

/// The pages of a document in display order: reordered, turned, deleted and duplicated pages of the original.
/// Applied to a copy of the original by `MuPDFDocument.apply(_:)`; the original is never changed.
struct PagePlan: Equatable, Sendable {
    var slots: [PageSlot]

    static func identity(pageCount: Int) -> PagePlan {
        PagePlan(slots: (0..<max(pageCount, 0)).map { PageSlot(source: $0) })
    }

    /// Slots are 0..<n in order and none is turned. A plan that drops pages from the end still looks like
    /// this, so compare `slots.count` with the original's page count too.
    var isIdentity: Bool {
        slots.enumerated().allSatisfy { $0.element.source == $0.offset && $0.element.turn == 0 }
    }

    func index(of id: UUID) -> Int? { slots.firstIndex { $0.id == id } }

    func slot(at display: Int) -> PageSlot? { slots.indices.contains(display) ? slots[display] : nil }

    /// Every display position that shows this page of the original (several when it was duplicated).
    func displayIndexes(ofSource source: Int) -> [Int] {
        slots.indices.filter { slots[$0].source == source }
    }

    /// Moves the slots to `index`, counted in the plan as it is before the move (so dropping onto the gap
    /// before slot 4 is index 4). Moved slots keep their relative order.
    mutating func move(_ ids: Set<UUID>, to index: Int) {
        let moving = slots.filter { ids.contains($0.id) }
        guard !moving.isEmpty else { return }
        let target = min(max(index, 0), slots.count)
        let before = slots[..<target].filter { !ids.contains($0.id) }.count
        var rest = slots.filter { !ids.contains($0.id) }
        rest.insert(contentsOf: moving, at: before)
        slots = rest
    }

    /// Turns the slots by a multiple of 90° (positive is clockwise); other amounts are ignored.
    mutating func rotate(_ ids: Set<UUID>, by degrees: Int) {
        guard degrees % 90 == 0 else { return }
        for i in slots.indices where ids.contains(slots[i].id) {
            slots[i].turn = ((slots[i].turn + degrees) % 360 + 360) % 360
        }
    }

    /// Removes the slots. Returns false, and changes nothing, when that would leave no pages or when none of
    /// the ids is in the plan.
    @discardableResult
    mutating func delete(_ ids: Set<UUID>) -> Bool {
        let kept = slots.filter { !ids.contains($0.id) }
        guard !kept.isEmpty, kept.count < slots.count else { return false }
        slots = kept
        return true
    }

    /// Puts a copy of each slot right after it: a new id, the same page and turn. Returns the copies' ids in
    /// display order.
    @discardableResult
    mutating func duplicate(_ ids: Set<UUID>) -> [UUID] {
        var result: [PageSlot] = []
        var copies: [UUID] = []
        for slot in slots {
            result.append(slot)
            guard ids.contains(slot.id) else { continue }
            let copy = PageSlot(source: slot.source, turn: slot.turn)
            result.append(copy)
            copies.append(copy.id)
        }
        slots = result
        return copies
    }

    /// Only these slots, in display order (for Extract).
    func subset(_ ids: Set<UUID>) -> PagePlan {
        PagePlan(slots: slots.filter { ids.contains($0.id) })
    }
}
