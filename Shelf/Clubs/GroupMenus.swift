import SwiftUI

// The menus of a group's tile and of a group's book. The "…" on either
// and a right-click open the same one.

/// A menu that is up: what it is about, and where in the window it opens.
struct OpenMenu<Subject> {
    let subject: Subject
    let anchor: CGRect

    /// At a button, whose frame in the window this is.
    init(_ subject: Subject, under button: CGRect) {
        self.subject = subject
        anchor = button
    }

    /// Where the pointer is, for a right-click.
    init(_ subject: Subject, at point: CGPoint) {
        self.subject = subject
        anchor = CGRect(origin: point, size: .zero)
    }
}

extension View {
    /// Shows `menu` while `open` is set.
    func anchoredMenu<Subject, Menu: View>(
        _ open: Binding<OpenMenu<Subject>?>, width: CGFloat,
        @ViewBuilder menu: @escaping (Subject) -> Menu
    ) -> some View {
        anchoredMenu(
            isPresented: Binding(get: { open.wrappedValue != nil }, set: { if !$0 { open.wrappedValue = nil } }),
            anchor: open.wrappedValue?.anchor ?? .zero, width: width
        ) {
            if let subject = open.wrappedValue?.subject { menu(subject) }
        }
    }
}

/// A "…" that hands over its own frame when clicked, to open a menu under.
struct MenuAnchorButton<Label: View>: View {
    let title: String
    let open: (CGRect) -> Void
    @ViewBuilder let label: Label

    @State private var frame = CGRect.zero

    var body: some View {
        Button { open(frame) } label: { label.contentShape(Rectangle()) }
            .buttonStyle(.drawn(in: Circle()))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .help(title)
            .accessibilityLabel(title)
    }
}

/// What a group's tile offers: how much it may tell you, its settings,
/// and the way out.
struct GroupTileMenu: View {
    let membership: Membership
    let settings: () -> Void
    let leave: () -> Void

    @Environment(\.closeCard) private var close
    @AppStorage private var level: String

    init(membership: Membership, settings: @escaping () -> Void, leave: @escaping () -> Void) {
        self.membership = membership
        self.settings = settings
        self.leave = leave
        _level = AppStorage(wrappedValue: NotifySettings.Level.all.rawValue, NotifySettings.levelKey(membership.id))
    }

    var body: some View {
        SectionLabel("Notifications")
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .padding(.bottom, 4)
        row(.all, "All activity", "Everything in this group", icon: "bell")
        row(.replies, "Replies only", "Just replies to your comments", icon: "arrowshape.turn.up.left")
        row(.nothing, "Mute", "Nothing from this group", icon: "bell.slash")
        Hairline()
            .padding(.vertical, 6)
        AnchoredMenuRow(title: "Group settings", icon: "gearshape") { close(then: settings) }
        AnchoredMenuRow(
            title: membership.isOwner ? "Disband group" : "Leave group",
            icon: "rectangle.portrait.and.arrow.right",
            destructive: true
        ) { close(then: leave) }
    }

    private func row(_ value: NotifySettings.Level, _ title: String, _ detail: String, icon: String) -> some View {
        AnchoredMenuRow(title: title, detail: detail, icon: icon, on: level == value.rawValue) {
            level = value.rawValue
        }
    }
}

/// What you can do with a group's book: your part in it, and for the host
/// the group's.
struct GroupBookMenu: View {
    /// Nil leaves its row out.
    var reviews: (() -> Void)?
    var stopReading: (() -> Void)?
    var finish: (() -> Void)?
    var remove: (() -> Void)?

    @Environment(\.closeCard) private var close

    var body: some View {
        row("Reviews", icon: "star", reviews)
        row("Stop reading with the group", icon: "person.badge.minus", stopReading)
        row("Mark as finished", detail: "Moves it to Finished together", icon: "checkmark", finish)
        row("Remove from group", icon: "trash", destructive: true, remove)
    }

    @ViewBuilder
    private func row(_ title: String, detail: String? = nil, icon: String, destructive: Bool = false, _ action: (() -> Void)?) -> some View {
        if let action {
            AnchoredMenuRow(title: title, detail: detail, icon: icon, destructive: destructive) { close(then: action) }
        }
    }
}
