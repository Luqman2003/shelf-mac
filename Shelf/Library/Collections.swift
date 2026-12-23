import SwiftUI

/// "Add to collection": tick the collections a book belongs in, or make
/// a new one on the spot. Changes save as they are ticked; Done only
/// closes.
struct AddToCollectionSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.closeCard) private var closeCard

    /// The shelf's key for the item: `book-<id>` or `series-<key>`.
    let item: String
    let title: String
    var eyebrow = "Add to collection"
    /// A line under the title, for a book that is not in the library yet:
    /// "It also goes in your library."
    var note: String?

    @State private var naming = false

    var body: some View {
        SheetPage(eyebrow: eyebrow, title: title) {
            if let note {
                Text(note)
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
            }
            VStack(spacing: 0) {
                ForEach(store.collections) { collection in
                    let on = collection.items.contains(item)
                    Button {
                        store.setItem(item, in: collection.id, included: !on)
                    } label: {
                        HStack(spacing: 14) {
                            CheckMark(on: on)
                            Text(collection.name)
                                .font(Token.sans(15, 400))
                                .foregroundStyle(Token.text)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(collection.items.count)")
                                .textStyle(.subhead)
                                .foregroundStyle(Token.textMuted)
                                .monospacedDigit()
                        }
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                        .overlay(alignment: .bottom) { Hairline() }
                    }
                    .buttonStyle(.row)
                    .accessibilityAddTraits(on ? [.isSelected] : [])
                }
                Button {
                    naming = true
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .regular))
                            .frame(width: 20)
                        Text("New collection").textStyle(.body)
                    }
                    .foregroundStyle(Token.text)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.row)
            }
        } foot: {
            Button("Done") { closeCard() }
                .buttonStyle(.shelf)
                .returnShortcut()
        }
        .namesNewCollection(isPresented: $naming) { collection in
            store.setItem(item, in: collection.id, included: true)
        }
    }
}

extension View {
    /// Asks for a name and makes a collection; `created` gets it.
    func namesNewCollection(isPresented: Binding<Bool>, created: @escaping (ShelfCollection) -> Void = { _ in }) -> some View {
        modifier(NewCollectionDialog(isPresented: isPresented, created: created))
    }

    /// Asks for another name for a collection, while `collection` is set.
    func renamesCollection(_ collection: Binding<ShelfCollection?>) -> some View {
        modifier(RenameCollectionDialog(collection: collection))
    }
}

private struct NewCollectionDialog: ViewModifier {
    @Environment(LibraryStore.self) private var store
    @Binding var isPresented: Bool
    let created: (ShelfCollection) -> Void

    func body(content: Content) -> some View {
        content.shelfDialog(isPresented: $isPresented) {
            NameDialog(
                title: "New collection",
                message: "Keep some of your books together, like manga or summer reads.",
                prompt: "Collection name", confirm: "Create"
            ) { created(store.addCollection(named: $0)) }
        }
    }
}

private struct RenameCollectionDialog: ViewModifier {
    @Environment(LibraryStore.self) private var store
    @Binding var collection: ShelfCollection?

    func body(content: Content) -> some View {
        content.shelfDialog(item: $collection) { collection in
            NameDialog(title: "Rename collection", name: collection.name, prompt: "Collection name", confirm: "Rename") {
                store.renameCollection(collection.id, to: $0)
            }
        }
    }
}

/// Chips that wrap onto as many lines as they need.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += line + spacing
                x = 0
                line = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            line = max(line, size.height)
        }
        return CGSize(width: min(widest, width), height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += line + spacing
                x = bounds.minX
                line = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}
