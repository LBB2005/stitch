import AppKit
import Observation
import PDFKit
import SwiftUI

/// Page thumbnails, drawn from the viewer's own pages (so placed signatures and text boxes show), cached
/// per slot (so pages moving around keep theirs) and redrawn when that page changes or the grid asks for a
/// different size.
@MainActor
@Observable
final class PageThumbnails {
    private var versions: [UUID: Int] = [:]
    @ObservationIgnored weak var pdfView: PDFView?
    @ObservationIgnored private var cache: [UUID: (width: CGFloat, image: NSImage)] = [:]

    func version(_ slot: UUID) -> Int { versions[slot] ?? 0 }

    func invalidate(slots: Set<UUID>) {
        for slot in slots {
            cache[slot] = nil
            versions[slot, default: 0] += 1
        }
    }

    /// Every page is a new one (the viewer swapped in a whole document).
    func invalidateAll() {
        invalidate(slots: Set(versions.keys).union(cache.keys))
    }

    func aspect(_ index: Int) -> CGFloat {
        guard let page = pdfView?.document?.page(at: index) else { return 11 / 8.5 }
        let b = page.bounds(for: .cropBox)
        let turned = (page.rotation / 90) % 2 != 0
        let w = turned ? b.height : b.width, h = turned ? b.width : b.height
        return w > 0 ? h / w : 11 / 8.5
    }

    /// Slot `slot`'s page, the viewer's page `index`, drawn for a thumbnail about `width` points wide. Rendered at
    /// twice the width rounded up to the next 40 pt (Retina), so dragging the sidebar only redraws when it
    /// crosses a 40 pt step.
    func image(slot: UUID, index: Int, width: CGFloat) -> NSImage? {
        _ = version(slot)
        let bucket = (width / 40).rounded(.up) * 40
        if let hit = cache[slot], hit.width == bucket { return hit.image }
        guard let page = pdfView?.document?.page(at: index) else { return nil }
        let w = bucket * 2
        let image = page.thumbnail(of: NSSize(width: w, height: w * aspect(index)), for: .cropBox)
        cache[slot] = (bucket, image)
        return image
    }
}

struct PagesPanel: View {
    let controller: DocumentWindowController
    @Environment(DocumentUI.self) private var ui
    /// Edit mode's keys (Delete, ⌘A, Escape) go to the grid while it has focus.
    @FocusState private var gridFocused: Bool

    private static let sidePadding: CGFloat = 14
    static let gap: CGFloat = 12
    private static let minThumb: CGFloat = 68

    /// How many thumbnails fit across a panel `width` points wide (at least `minThumb` each).
    static func columns(forWidth width: CGFloat) -> Int {
        max(1, Int((width - 2 * sidePadding + gap) / (minThumb + gap)))
    }

    /// The to-do badge's text for a page's open to-dos, or nil when there are none.
    static func todoTag(_ open: [TodoItem]) -> String? {
        if open.contains(where: { $0.kind == .signature }) { return "Sign here" }
        if open.contains(where: { $0.kind == .initials }) { return "Initials to do" }
        if !open.isEmpty { return "\(open.count) to fill in" }
        return nil
    }

    var body: some View {
        let slots = ui.shownPlan.slots
        let count = slots.count
        let editing = ui.editingPages
        PanelScaffold(title: "Pages") {
            HStack(spacing: 10) {
                Text(count == 1 ? "1 page" : "\(count) pages").font(.system(size: 11)).foregroundStyle(.secondary)
                Button(editing ? "Done" : "Edit") { controller.setEditingPages(!editing) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: editing ? .semibold : .regular))
                    .foregroundStyle(Color.accentColor)
                    .help(editing ? "Stop editing pages (Escape)" : "Reorder, rotate, duplicate, extract or delete pages")
            }
        } content: {
            GeometryReader { geo in
                let columns = Self.columns(forWidth: geo.size.width)
                let thumb = max(1, ((geo.size.width - 2 * Self.sidePadding - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down))
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(thumb), spacing: Self.gap, alignment: .top), count: columns),
                                  alignment: .center, spacing: Self.gap) {
                            ForEach(0..<count, id: \.self) { index in
                                PageThumb(controller: controller, slot: slots[index].id, index: index, width: thumb) {
                                    if editing { gridFocused = true }
                                }
                                .id(index)
                            }
                        }
                        .padding(.horizontal, Self.sidePadding)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                    }
                    // The gaps between pages take a drop too, so a drag crossing them doesn't flicker.
                    .onDrop(of: [.text], delegate: PageGapDropDelegate(controller: controller))
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if editing { PageActionBar(controller: controller) }
                    }
                    .onChange(of: ui.currentPage) { _, page in
                        withAnimation(.snappy(duration: 0.2)) { proxy.scrollTo(page) }
                    }
                    .onAppear { proxy.scrollTo(ui.currentPage) }
                }
            }
            .focusable(editing)
            .focusEffectDisabled()
            .focused($gridFocused)
            .onDeleteCommand { controller.deleteSelectedPages() }
            .onCommand(#selector(NSResponder.selectAll(_:))) { controller.selectAllPages() }
            .onExitCommand { if editing { controller.setEditingPages(false) } }
            .onChange(of: editing, initial: true) { _, on in gridFocused = on }
        }
    }
}

private struct PageThumb: View {
    let controller: DocumentWindowController
    let slot: UUID
    let index: Int
    let width: CGFloat
    /// Called after a click in Edit mode, so the grid takes the keyboard.
    let clicked: () -> Void
    @Environment(DocumentUI.self) private var ui

    var body: some View {
        let thumbs = controller.thumbnails
        let current = ui.currentPage == index
        let editing = ui.editingPages
        let selected = editing && ui.pageSelection.contains(slot)
        let changes = controller.changeCount(onPage: index)
        let open = ui.todo.filter { $0.page == index && !$0.done }
        let todo = PagesPanel.todoTag(open)
        let dragged = ui.draggingPages.contains(slot) && ui.pageDragOver != nil
        Group {
            if let image = thumbs.image(slot: slot, index: index, width: width) {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                Color.white
            }
        }
        .frame(width: width, height: width * thumbs.aspect(index))
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.5)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(Color.accentColor.opacity(selected ? 0.28 : 0))
                .padding(-5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(current ? Color.accentColor : .clear, lineWidth: 2.5)
                .padding(-4)
        )
        .overlay(alignment: .bottom) { numberCapsule(current) }
        .overlay(alignment: .topTrailing) { todoBadge(todo) }
        .overlay(alignment: .topLeading) { changeDot(changes) }
        .overlay(alignment: .bottomTrailing) { if editing { checkmark(selected) } }
        .overlay(alignment: insertBefore ? .leading : .trailing) { insertionLine }
        .opacity(dragged ? 0.4 : 1)
        .contentShape(Rectangle())
        .onTapGesture { click() }
        .modifier(PageDrag(controller: controller, slot: slot, width: width, enabled: editing))
        .contextMenu { PageActionsMenu(controller: controller, ids: PageSelection.targets(slot, selection: controller.selectedPages)) }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel("Page \(index + 1)\(changes > 0 ? ", \(changes) changes" : "")\(todo.map { ", \($0)" } ?? "")")
        .accessibilityAction { click() }
    }

    private func click() {
        if ui.editingPages {
            let flags = NSEvent.modifierFlags
            controller.clickPage(slot, command: flags.contains(.command), shift: flags.contains(.shift))
            clicked()
        } else {
            controller.goToPage(index)
        }
    }

    private var insertBefore: Bool { ui.pageDrop?.before ?? true }

    /// The blue line where dragged pages will land, in the gap beside this page (as in the Arrange grid).
    @ViewBuilder private var insertionLine: some View {
        if ui.pageDrop?.target == slot {
            Capsule()
                .fill(Color.accentColor)
                .frame(width: 3)
                .padding(.vertical, -4)
                .offset(x: (insertBefore ? -1 : 1) * (PagesPanel.gap / 2 + 1.5))
        }
    }

    /// Edit mode's selection mark: an empty circle, or a filled checkmark once selected.
    private func checkmark(_ selected: Bool) -> some View {
        ZStack {
            Circle().fill(selected ? Color.accentColor : Color.white.opacity(0.85))
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Circle().strokeBorder(.black.opacity(0.3), lineWidth: 1)
            }
        }
        .frame(width: 16, height: 16)
        .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
        .padding(4)
    }

    private func numberCapsule(_ current: Bool) -> some View {
        Text("\(index + 1)")
            .font(.system(size: 10, weight: current ? .semibold : .regular, design: .monospaced))
            .foregroundStyle(current ? Color.accentColor : Color.black.opacity(0.7))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            // The page is always white, so the capsule is too: the same in light and dark.
            .background(Color.white.opacity(0.92), in: Capsule())
            .overlay(Capsule().strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
            .padding(.bottom, 6)
    }

    private static let todoOrange = Color(nsColor: .systemOrange)

    @ViewBuilder private func todoBadge(_ todo: String?) -> some View {
        if let todo {
            ZStack {
                Circle().fill(Self.todoOrange)
                Image(systemName: "pencil.and.scribble")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 20, height: 20)
            .help(todo)
            .padding(5)
        }
    }

    @ViewBuilder private func changeDot(_ changes: Int) -> some View {
        if changes > 0 {
            Circle()
                .fill(Color.accentColor)
                .frame(width: 6, height: 6)
                .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1))
                .help(changes == 1 ? "1 change" : "\(changes) changes")
                .padding(7)
        }
    }
}
