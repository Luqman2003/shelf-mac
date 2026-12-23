import SwiftUI
import UIKit

/// Settings › Collections: which one the shelf opens on, and the
/// collections themselves, in the order of the shelf's tabs.
struct CollectionSettings: View {
    @Environment(LibraryStore.self) private var store

    /// "last", "all", or a collection's id.
    @AppStorage("library.openOn") private var openOn = "last"

    @State private var naming = false
    @State private var renaming: ShelfCollection?
    @State private var deleting: ShelfCollection?
    /// The row being dragged, and how far.
    @State private var dragging: ShelfCollection.ID?
    @State private var dragOffset: CGFloat = 0

    private let rowHeight: CGFloat = 56

    private var openOptions: [(value: String, label: String)] {
        [("last", "Last opened"), ("all", "All books")]
            + store.collections.map { ($0.id.uuidString, $0.name) }
    }

    var body: some View {
        ShelfPage(title: "Collections", spacing: 28) {
            VStack(alignment: .leading, spacing: 10) {
                DropdownRow(title: "Open Library on", selection: $openOn, options: openOptions)
                Text("Which collection your Library shows when you open the app.")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
            }

            PageSection(
                title: "Your collections",
                footer: store.collections.count > 1 ? "Drag to reorder. This is the order of the tabs in your Library." : nil
            ) {
                ForEach(Array(store.collections.enumerated()), id: \.element.id) { index, collection in
                    row(collection, at: index)
                        .offset(y: offset(of: index))
                        .zIndex(dragging == collection.id ? 1 : 0)
                }
                Button { naming = true } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .medium))
                            .frame(width: 28, height: 28)
                            .background(Token.accentWash, in: Circle())
                            .padding(.leading, -4)
                        Text("New collection").textStyle(.body)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Token.accent)
                    .frame(minHeight: rowHeight)
                    .contentShape(Rectangle())
                    .overlay(alignment: .bottom) { Hairline() }
                }
                .buttonStyle(.row)
            }
        }
        // The page holds still while a row is being moved.
        .scrollDisabled(dragging != nil)
        // A collection that was opened on and then deleted: back to the
        // one last opened.
        .onAppear {
            if !openOptions.contains(where: { $0.value == openOn }) { openOn = "last" }
        }
        .namesNewCollection(isPresented: $naming)
        .renamesCollection($renaming)
        .shelfDialog(item: $deleting) { collection in
            DialogText(
                title: "Delete “\(collection.name)”?",
                message: "Only the collection is deleted. Its books stay in your library."
            )
            DialogButtons(confirm: "Delete", destructive: true) { delete(collection) }
        }
    }

    private func delete(_ collection: ShelfCollection) {
        if openOn == collection.id.uuidString { openOn = "last" }
        store.removeCollection(collection.id)
    }

    private func actions(for collection: ShelfCollection, at index: Int) -> [DropdownAction] {
        var actions = [DropdownAction(label: "Rename", systemImage: "pencil") { renaming = collection }]
        if index > 0 {
            actions.append(DropdownAction(label: "Move up", systemImage: "arrow.up") { move(index, to: index - 1) })
        }
        if index < store.collections.count - 1 {
            actions.append(DropdownAction(label: "Move down", systemImage: "arrow.down") { move(index, to: index + 1) })
        }
        actions.append(DropdownAction(label: "Delete", systemImage: "trash", destructive: true) { deleting = collection })
        return actions
    }

    private func row(_ collection: ShelfCollection, at index: Int) -> some View {
        let lifted = dragging == collection.id
        let count = collection.items.count
        let actions = actions(for: collection, at: index)
        return HStack(spacing: 14) {
            GripHandle()
                .frame(width: 20, height: rowHeight)
                // A wider place to hold than the dots themselves.
                .overlay {
                    ReorderHandle { moved in
                        if dragging == nil {
                            withAnimation(.snappy(duration: 0.15)) { dragging = collection.id }
                        }
                        dragOffset = moved
                    } ended: {
                        drop(from: index)
                    }
                    .padding(.horizontal, -10)
                }
                .accessibilityHidden(true)
            Text(collection.name)
                .textStyle(.body)
                .foregroundStyle(Token.text)
                .lineLimit(1)
                .help(collection.name)
            Spacer(minLength: 8)
            Text(count == 1 ? "1 book" : "\(count) books")
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
            DropdownMenuButton(title: "\(collection.name) options", actions: actions)
        }
        .frame(minHeight: rowHeight)
        .background(Token.background)
        .overlay(alignment: .bottom) { Hairline() }
        .shadow(color: .black.opacity(lifted ? 0.12 : 0), radius: 12, y: 6)
        .scaleEffect(lifted ? 1.02 : 1)
        .rightClickMenu(actions)
        .accessibilityElement(children: .combine)
        .accessibilityMenu(actions)
    }

    // MARK: Reordering

    /// The row lands where it was let go, and the others close up.
    private func drop(from index: Int) {
        let target = destination(from: index)
        withAnimation(.snappy(duration: 0.2)) {
            if target != index { move(index, to: target) }
            dragging = nil
            dragOffset = 0
        }
    }

    private func move(_ index: Int, to target: Int) {
        store.moveCollections(fromOffsets: IndexSet(integer: index), toOffset: target > index ? target + 1 : target)
    }

    private func destination(from index: Int) -> Int {
        let moved = Int((dragOffset / rowHeight).rounded())
        return min(max(index + moved, 0), store.collections.count - 1)
    }

    /// Where a row sits while another is dragged.
    private func offset(of index: Int) -> CGFloat {
        guard let dragging, let from = store.collections.firstIndex(where: { $0.id == dragging }) else { return 0 }
        if index == from { return dragOffset }
        let to = destination(from: from)
        if from < to, index > from, index <= to { return -rowHeight }
        if from > to, index >= to, index < from { return rowHeight }
        return 0
    }
}

/// Where the handle is held. The drag is UIKit's so that the page's
/// scrolling waits on it: a drag that starts on the dots moves the row,
/// and never the page under it.
private struct ReorderHandle: UIViewRepresentable {
    /// How far the pointer has gone up or down since it was pressed.
    var moved: (CGFloat) -> Void
    var ended: () -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.handle = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(handle: self) }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var handle: ReorderHandle

        init(handle: ReorderHandle) { self.handle = handle }

        @objc func pan(_ pan: UIPanGestureRecognizer) {
            switch pan.state {
            case .began, .changed:
                // Measured against the window: the row, and this view in
                // it, move with the pointer.
                handle.moved(pan.translation(in: nil).y)
            case .ended, .cancelled, .failed:
                handle.ended()
            default:
                break
            }
        }

        /// The page scrolls only once this has given up.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other.view is UIScrollView
        }
    }
}

/// Six dots, two by three: the handle a row is dragged by.
struct GripHandle: View {
    var body: some View {
        Canvas { context, size in
            let dot: CGFloat = 2.6
            for column in 0 ..< 2 {
                for row in 0 ..< 3 {
                    let x = size.width / 2 + (column == 0 ? -3 : 3)
                    let y = size.height / 2 + CGFloat(row - 1) * 6
                    context.fill(Path(ellipseIn: CGRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot)), with: .color(Token.accent))
                }
            }
        }
    }
}
