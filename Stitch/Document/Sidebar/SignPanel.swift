import AppKit
import SwiftUI

/// Your signature, initials, today's date and a text box, as cards to drag onto the page (or click, then
/// click the page), and the signing items already on this document.
struct SignPanel: View {
    let controller: DocumentWindowController
    @Environment(DocumentUI.self) private var ui
    @Environment(SignatureStore.self) private var store

    var body: some View {
        let signing = controller.session.overlays.filter(\.isSigning)
        PanelScaffold(title: "Sign") {
            Menu {
                Button("Change Default Signature…") { controller.createSignature(initials: false) }
                Button("Change Default Initials…") { controller.createSignature(initials: true) }
                Divider()
                Button("Add Another Signature…") { controller.addSignature(initials: false) }
                Button("Add More Initials…") { controller.addSignature(initials: true) }
                Divider()
                Button("Manage in Settings…") { SettingsOpener.open(tab: .signatures) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Change, add or manage your signatures and initials")
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    RevealGate(controller: controller, reason: "show your signature") {
                        VStack(spacing: 8) {
                            if let sig = store.signature {
                                PlaceCard(item: .signature, title: "Signature", shortcut: "⌥⌘S", controller: controller) {
                                    SignatureImage(signature: sig, height: 38)
                                }
                            } else {
                                CreateCard(title: "Create Signature…") { controller.createSignature(initials: false) }
                            }
                            HStack(spacing: 8) {
                                if let initials = store.initials {
                                    PlaceCard(item: .initials, title: "Initials", shortcut: "⌥⌘I", controller: controller) {
                                        SignatureImage(signature: initials, height: 26)
                                    }
                                } else {
                                    CreateCard(title: "Create Initials…") { controller.createSignature(initials: true) }
                                }
                                PlaceCard(item: .date, title: "Today", shortcut: "⇧⌘D", controller: controller) {
                                    Text(controller.formattedDate)
                                        .font(.system(size: 12))
                                        .foregroundStyle(Color(cgColor: TextBox.Ink.black.cgColor))
                                }
                            }
                            others
                        }
                    }
                    PlaceCard(item: .textBox, title: "Text Box", shortcut: "⌥⌘T", controller: controller) {
                        Text("Type anything")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(cgColor: TextBox.Ink.black.cgColor).opacity(0.55))
                    }
                    Text("Drag onto the page, or click a card and then the page. Dropped on a signature line, it fits the line.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    PanelSection(title: "On this document", trailing: signing.isEmpty ? nil : "\(signing.count)")
                    if signing.isEmpty {
                        Text("Nothing signed yet").font(.system(size: 12)).foregroundStyle(.tertiary)
                    }
                    ForEach(signing) { overlay in
                        Button {
                            controller.selectOverlay(overlay.id)
                        } label: {
                            HStack {
                                Image(systemName: overlay.textBox == nil ? "signature" : "textformat")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 16)
                                Text(overlay.kindLabel).font(.system(size: 12))
                                Spacer()
                                Text("p. \(overlay.page + 1)").font(.system(size: 10).monospacedDigit()).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
    }
}

private struct Other: Identifiable {
    var index: Int
    var initials: Bool
    var id: String { "\(initials)-\(index)" }
}

private extension SignPanel {
    func card(_ other: Other) -> some View {
        let index = other.index, initials = other.initials
        return PlaceCard(item: .savedSignature(index, initials: initials),
                         title: "\(initials ? "Initials" : "Signature") \(index + 1)", shortcut: nil, controller: controller) {
            if let sig = store.signature(at: index, initials: initials) {
                SignatureImage(signature: sig, height: initials ? 22 : 30, maxWidth: initials ? 70 : 180)
            }
        }
        .contextMenu {
            Button(initials ? "Make Default Initials" : "Make Default Signature") {
                controller.makeDefaultSignature(at: index, initials: initials)
            }
            Button("Delete", role: .destructive) { controller.deleteSignature(at: index, initials: initials) }
        }
    }

    /// Your other saved signatures and initials (not the defaults), two to a row.
    @ViewBuilder var others: some View {
        let more = store.signatures.indices.dropFirst().map { Other(index: $0, initials: false) }
            + store.allInitials.indices.dropFirst().map { Other(index: $0, initials: true) }
        if !more.isEmpty {
            PanelSection(title: "Others", trailing: nil)
            // Signatures are wide: one to a row. Initials fit two to a row.
            ForEach(more.filter { !$0.initials }) { card($0) }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(more.filter(\.initials)) { card($0) }
            }
            Text("Right-click one to make it your default (used by ⌥⌘S, ⌥⌘I and the To-Do list).")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension Overlay {
    var kindLabel: String {
        switch kind {
        case .signature: "Signature"
        case .initials: "Initials"
        case .text(let box): box.text.isEmpty ? "Text box" : box.text
        }
    }
}

/// A draggable card: a white "paper" preview of what will be placed.
struct PlaceCard<Preview: View>: View {
    let item: PlaceItem
    let title: String
    let shortcut: String?
    let controller: DocumentWindowController
    @ViewBuilder var preview: () -> Preview
    @Environment(DocumentUI.self) private var ui
    @State private var hovering = false

    var body: some View {
        let armed = ui.tool == .place(item)
        VStack(alignment: .leading, spacing: 4) {
            preview()
                .frame(maxWidth: .infinity, minHeight: 34)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.black.opacity(0.1), lineWidth: 0.5))
            HStack {
                Text(title).font(.system(size: 11, weight: .medium))
                Spacer(minLength: 2)
                if let shortcut { Text(shortcut).font(.system(size: 10)).foregroundStyle(.tertiary) }
            }
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(armed ? Color.accentColor.opacity(0.16) : Color.primary.opacity(hovering ? 0.08 : 0.045)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(armed ? Color.accentColor : .clear, lineWidth: 1.5))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { controller.arm(item) }
        .onDrag { item.itemProvider() }
        .help("Drag onto the page, or click and then click the page")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { controller.place(item) }
    }
}

private struct CreateCard: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "plus")
                .font(.system(size: 12))
                .frame(maxWidth: .infinity, minHeight: 58)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A saved signature drawn as an image.
struct SignatureImage: View {
    let signature: Signature
    let height: CGFloat
    var maxWidth: CGFloat = 180

    var body: some View {
        var size = signature.size(height: height)
        if size.width > maxWidth { size = CGSize(width: maxWidth, height: maxWidth / signature.aspect) }
        let sig = signature
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            sig.draw(in: ctx, size: rect.size)
            return true
        }
        return Image(nsImage: image).frame(width: size.width, height: size.height)
    }
}
