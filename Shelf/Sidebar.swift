import SwiftUI

// The app's five screens, down the left side of the window, with you at the
// foot. Drawn here because the system's own sidebar cannot float over the
// page.

/// The screens beside the sidebar.
///
/// The button by the traffic lights hides the sidebar, and brings it back
/// for good. Hidden, it also comes up over the page while the pointer is on
/// the button or on the sidebar itself, and nothing on the page moves.
struct SidebarLayout<Content: View>: View {
    @Binding var selection: RootTab
    let showsGroups: Bool
    /// The theme and accent, which every color here is resolved against.
    let look: String
    @ViewBuilder let content: Content

    @AppStorage("sidebar") private var isPinned = true
    @State private var isPeeking = false
    @State private var isOnButton = false
    @State private var isOnSidebar = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let updater = AppUpdater.shared

    var body: some View {
        ZStack(alignment: .topLeading) {
            content.padding(.leading, isPinned ? Sidebar.width : 0)
            if isPinned || isPeeking {
                Sidebar(selection: $selection, showsGroups: showsGroups, isFloating: !isPinned)
                    .id(look)
                    .onHover { isOnSidebar = $0 }
                    .accessibilitySortPriority(1)
                    .transition(reduceMotion ? .opacity : .move(edge: .leading))
            }
            toggle.id(look).accessibilitySortPriority(2)
        }
        .accessibilityElement(children: .contain)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: isPinned)
        .animation(.snappy(duration: 0.22), value: isPeeking)
        // Leaving waits a moment: on the way from the button to a row the
        // pointer is on neither.
        .task(id: isLeaving) {
            guard isLeaving, (try? await Task.sleep(for: .seconds(0.25))) != nil else { return }
            isPeeking = false
        }
        .onChange(of: MenuAnswers.shared.frontLayer) { stopPeeking() }
        // Asked for, the answer is in the sidebar.
        .onChange(of: updater.isAsked && updater.hasNotice) { _, isAnswered in
            guard isAnswered else { return }
            updater.isAsked = false
            isPinned = true
        }
        .menuCommand(.sidebar, title: isPinned ? "Hide Sidebar" : "Show Sidebar", perform: togglePinned)
    }

    /// In the title bar, beside the traffic lights. In full screen there are
    /// none, and it stands over the icons of the rows.
    private var toggle: some View {
        Button(action: togglePinned) {
            Image(systemName: "sidebar.left")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(Token.textMuted)
                .frame(width: 30, height: 24)
                .contentShape(Rectangle())
                .overlay(alignment: .topTrailing) {
                    if !isPinned, updater.hasNotice {
                        Circle().fill(Token.accentFill).frame(width: 6, height: 6).padding(3)
                    }
                }
        }
        .buttonStyle(.icon)
        .onHover { isOn in
            isOnButton = isOn
            if isOn, !isPinned { isPeeking = true }
        }
        .help(isPinned ? "Hide sidebar (⌃⌘S)" : "Show sidebar (⌃⌘S)")
        .accessibilityLabel(isPinned ? "Hide sidebar" : "Show sidebar")
        .accessibilityValue(!isPinned && updater.hasNotice ? "New version available" : "")
        .padding(.leading, TitleBar.shared.isGone ? 13 : 80)
        .padding(.top, 4)
        .ignoresSafeArea()
    }

    private var isLeaving: Bool { isPeeking && !isOnButton && !isOnSidebar }

    private func togglePinned() {
        stopPeeking()
        isPinned.toggle()
    }

    /// A view that goes, or is covered, may not hear the pointer leave it.
    private func stopPeeking() {
        isPeeking = false
        isOnButton = false
        isOnSidebar = false
    }
}

struct Sidebar: View {
    static var width: CGFloat { 204 }

    @Binding var selection: RootTab
    let showsGroups: Bool
    /// Over the page rather than beside it.
    let isFloating: Bool

    @Environment(ClubStore.self) private var clubs
    @Environment(ActivityStore.self) private var activity
    @AppStorage(Profile.nameKey) private var savedName = ""
    @AppStorage(Profile.colorKey) private var savedColor: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(RootTab.allCases.filter { $0 != .profile && ($0 != .groups || showsGroups) }, id: \.self) { tab in
                row(tab) {
                    Image(systemName: tab.systemImage)
                        .font(.system(size: 15))
                        .frame(width: 24)
                    Text(tab.title)
                    Spacer(minLength: 0)
                    if tab == .groups, activity.unreadCount > 0 { UnreadBadge(count: activity.unreadCount) }
                }
                .accessibilityValue(tab == .groups && activity.unreadCount > 0 ? "\(activity.unreadCount) unread" : "")
            }
            Spacer(minLength: 0)
            if AppUpdater.shared.hasNotice { UpdateNotice().padding(.bottom, 6) }
            row(.profile, height: 44) {
                YouDot(index: savedColor ?? Profile.color(in: clubs), name: name, size: 28)
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
            }
            .accessibilityLabel("Profile, \(name)")
        }
        .padding(.horizontal, 8)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(width: Self.width)
        // Takes the clicks between the rows, which the page would.
        .contentShape(Rectangle())
        .onTapGesture {}
        .background {
            Token.card
                .overlay(alignment: .trailing) { Token.border.frame(width: Token.hairline) }
                .shadow(color: .black.opacity(isFloating && Theme.current != .eReader ? 0.28 : 0), radius: 16, x: 4)
                .ignoresSafeArea()
                // The window is dragged by the title bar.
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sidebar")
    }

    private var name: String {
        _ = savedName // observed, so a rename redraws
        let name = Profile.name(in: clubs)
        return name.isEmpty ? "Reader" : name
    }

    private func row(_ tab: RootTab, height: CGFloat = 34, @ViewBuilder label: () -> some View) -> some View {
        let isSelected = selection == tab
        return Button {
            if isSelected { MainWindow.showFirstPage() } else { selection = tab }
        } label: {
            HStack(spacing: 8, content: label)
                .font(Token.sans(14, isSelected ? 540 : 440))
                .foregroundStyle(isSelected ? Token.text : Token.textMuted)
                .padding(.horizontal, 8)
                .frame(height: height)
                .background(isSelected ? Token.fill : .clear, in: RoundedRectangle(cornerRadius: Token.Radius.md))
                .contentShape(Rectangle())
        }
        .buttonStyle(.icon)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
