import SwiftUI
import UniformTypeIdentifiers

/// The Pages panel's Edit mode pieces: dragging pages to a new place, the action bar and the right-click menu.
/// What they decide lives in `PageSelection`; what they do goes through `DocumentWindowController`.

/// Drags a page (or, when it's selected, the selection) in Edit mode. The drag carries a token naming it, so a
/// drop only moves pages for the drag that started here.
struct PageDrag: ViewModifier {
    let controller: DocumentWindowController
    let slot: UUID
    let width: CGFloat
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content
                .onDrag { NSItemProvider(object: controller.beginPageDrag(slot) as NSString) }
                .onDrop(of: [.text], delegate: PageDropDelegate(controller: controller, target: slot, width: width))
        } else {
            content
        }
    }
}

/// A page under the drag: the insertion line goes on the side of it the pointer is on (as `ArrangeView`'s
/// `TileDropDelegate` does).
private struct PageDropDelegate: DropDelegate {
    let controller: DocumentWindowController
    let target: UUID
    let width: CGFloat

    func validateDrop(info: DropInfo) -> Bool { !controller.ui.draggingPages.isEmpty }
    func dropEntered(info: DropInfo) { update(info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { controller.clearPageDrop(over: target) }

    func performDrop(info: DropInfo) -> Bool {
        let provider = info.itemProviders(for: [.text]).first
        return controller.dropPages { done in
            guard let provider else { return done(nil) }
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                let token = (object as? NSString).map { String($0) }
                Task { @MainActor in done(token) }
            }
        }
    }

    private func update(_ info: DropInfo) {
        controller.updatePageDrop(over: target, before: info.location.x < width / 2)
    }
}

/// The space between pages: keeps the dragged pages faded while the pointer crosses a gap, and a drop there
/// ends the drag without moving anything.
struct PageGapDropDelegate: DropDelegate {
    /// Stands for "a gap" where a page's slot id would go.
    private static let gap = UUID()
    let controller: DocumentWindowController

    func validateDrop(info: DropInfo) -> Bool { !controller.ui.draggingPages.isEmpty }
    func dropEntered(info: DropInfo) { controller.ui.pageDragOver = Self.gap }
    func dropExited(info: DropInfo) { controller.clearPageDrop(over: Self.gap) }

    func performDrop(info: DropInfo) -> Bool {
        controller.endPageDrag()
        return false
    }
}

/// Pinned to the bottom of the Pages panel while editing: acts on the selected pages.
struct PageActionBar: View {
    let controller: DocumentWindowController
    @Environment(DocumentUI.self) private var ui

    var body: some View {
        let ids = controller.selectedPages
        let none = ids.isEmpty
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                icon("rotate.left", "Rotate Left", help: "Rotate the selected pages left (⌘L)") {
                    controller.rotatePages(ids, by: -90)
                }
                .disabled(none)
                icon("rotate.right", "Rotate Right", help: "Rotate the selected pages right (⌘R)") {
                    controller.rotatePages(ids, by: 90)
                }
                .disabled(none)
                icon("plus.square.on.square", "Duplicate", help: "Put a copy of each selected page after it") {
                    controller.duplicatePages(ids)
                }
                .disabled(none)
                icon("sparkles", "Ask AI", help: "Ask AI about the selected pages only") {
                    controller.askAIAbout(pages: ids)
                }
                .disabled(none)
                Spacer(minLength: 2)
                Button { controller.extractPages(ids) } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "square.and.arrow.up.on.square")
                        Text("Extract")
                    }
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .fixedSize()
                }
                .buttonStyle(.borderless)
                .help("Save the selected pages as a new PDF and open it in a new tab")
                .disabled(none)
                Spacer(minLength: 2)
                icon("trash", "Delete", help: "Delete the selected pages (⌫)") {
                    controller.deleteSelectedPages()
                }
                .disabled(!PageSelection.canDelete(ids, of: ui.shownPlan.slots.map(\.id)))
            }
            .padding(.horizontal, 8)
            .frame(height: 36)
        }
        .background(.bar)
    }

    private func icon(_ symbol: String, _ label: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
        .accessibilityLabel(label)
    }
}

/// A page's right-click menu, in Edit mode or not: acts on `ids` (the selection if the page is in it, else
/// that page).
struct PageActionsMenu: View {
    let controller: DocumentWindowController
    let ids: Set<UUID>

    var body: some View {
        Button("Rotate Left") { controller.rotatePages(ids, by: -90) }
        Button("Rotate Right") { controller.rotatePages(ids, by: 90) }
        Button("Duplicate") { controller.duplicatePages(ids) }
        Button("Extract") { controller.extractPages(ids) }
        Button("Ask AI About \(ids.count == 1 ? "This Page" : "These Pages")") { controller.askAIAbout(pages: ids) }
        Divider()
        Button("Delete", role: .destructive) { controller.deletePages(ids) }
            .disabled(!PageSelection.canDelete(ids, of: controller.ui.shownPlan.slots.map(\.id)))
    }
}
