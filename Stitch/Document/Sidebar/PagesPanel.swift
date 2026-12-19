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

    private static let sidePadding: CGFloat = 14
    private static let gap: CGFloat = 12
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
        PanelScaffold(title: "Pages") {
            Text(count == 1 ? "1 page" : "\(count) pages").font(.system(size: 11)).foregroundStyle(.secondary)
        } content: {
            GeometryReader { geo in
                let columns = Self.columns(forWidth: geo.size.width)
                let thumb = max(1, ((geo.size.width - 2 * Self.sidePadding - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down))
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(thumb), spacing: Self.gap, alignment: .top), count: columns),
                                  alignment: .center, spacing: Self.gap) {
                            ForEach(0..<count, id: \.self) { index in
                                PageThumb(controller: controller, slot: slots[index].id, index: index, width: thumb).id(index)
                            }
                        }
                        .padding(.horizontal, Self.sidePadding)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                    }
                    .onChange(of: ui.currentPage) { _, page in
                        withAnimation(.snappy(duration: 0.2)) { proxy.scrollTo(page) }
                    }
                    .onAppear { proxy.scrollTo(ui.currentPage) }
                }
            }
        }
    }
}

private struct PageThumb: View {
    let controller: DocumentWindowController
    let slot: UUID
    let index: Int
    let width: CGFloat
    @Environment(DocumentUI.self) private var ui

    var body: some View {
        let thumbs = controller.thumbnails
        let current = ui.currentPage == index
        let session = controller.session
        let changes = session.overlays.filter { $0.page == index }.count + session.textEdits.filter { $0.page == index }.count
            + session.moves.filter { $0.page == index }.count
        let open = ui.todo.filter { $0.page == index && !$0.done }
        let todo = PagesPanel.todoTag(open)
        Button {
            controller.goToPage(index)
        } label: {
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
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(current ? Color.accentColor : .clear, lineWidth: 2.5)
                    .padding(-4)
            )
            .overlay(alignment: .bottom) { numberCapsule(current) }
            .overlay(alignment: .topTrailing) { todoBadge(todo) }
            .overlay(alignment: .topLeading) { changeDot(changes) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Page \(index + 1)\(changes > 0 ? ", \(changes) changes" : "")\(todo.map { ", \($0)" } ?? "")")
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
