import SwiftUI
import UIKit
import UserNotifications

/// Settings › Notifications: whether Shelf may tell you anything, about
/// what, and how much each group may say. The app posts these itself
/// when it checks your groups (see `ActivityStore`).
struct NotificationSettings: View {
    @Environment(ClubStore.self) private var clubs
    @Environment(ActivityStore.self) private var activity

    @AppStorage(NotifySettings.onKey) private var on = true
    @AppStorage(NotifySettings.repliesKey) private var replies = true
    @AppStorage(NotifySettings.commentsKey) private var comments = false
    @AppStorage(NotifySettings.membersKey) private var members = true
    @AppStorage(NotifySettings.proposalsKey) private var proposals = true

    /// What macOS allows, read on the way in and on every return.
    @State private var status: UNAuthorizationStatus?

    var body: some View {
        ShelfPage(title: "Notifications") {
            ToggleRow(title: "Allow notifications", detail: allowDetail, isOn: allow)

            Group {
                PageSection(title: "Comments") {
                    ToggleRow(title: "Replies to my comments", detail: "When someone replies to something I wrote", isOn: $replies)
                    ToggleRow(title: "New comments in my book", detail: "From my groups, only up to where I’ve read", isOn: $comments)
                }
                PageSection(title: "Groups") {
                    ToggleRow(title: "New members", detail: "When someone joins one of my groups", isOn: $members)
                    ToggleRow(title: "Book suggestions", detail: "When someone suggests what to read next", isOn: $proposals)
                }
                if !clubs.memberships.isEmpty {
                    PageSection(title: "Per group", footer: "You’ll get these while Shelf is open. It checks your groups every 15 minutes.") {
                        ForEach(clubs.memberships) { membership in
                            NavigationLink {
                                GroupNotificationSettings(membership: membership)
                            } label: {
                                GroupLevelRow(membership: membership)
                            }
                            .buttonStyle(.row)
                        }
                    }
                }
            }
            .disabled(!allowed)
            .opacity(allowed ? 1 : 0.45)
        }
        .task { await readStatus() }
        .onChange(of: comments) { _, on in activity.showsComments = on }
        .onFrontChange { if $0 { Task { await readStatus() } } }
    }

    /// On here and not refused in System Settings.
    private var allowed: Bool { on && status != .denied }

    private var allowDetail: String {
        guard on else { return "Off" }
        switch status {
        case .denied: return "Turned off for Shelf in System Settings"
        case .notDetermined: return "On · Shelf will ask first"
        default: return "On"
        }
    }

    /// Turning it on asks macOS, the first time; after a refusal only
    /// System Settings can undo it, so the switch goes there.
    private var allow: Binding<Bool> {
        Binding(
            get: { allowed },
            set: { wanted in
                on = wanted
                guard wanted else { return }
                Task {
                    switch status {
                    case .notDetermined:
                        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                    case .denied:
                        if let url = Self.systemSettings {
                            await UIApplication.shared.open(url)
                        }
                    default: break
                    }
                    await readStatus()
                }
            }
        )
    }

    /// Shelf's own page under Notifications. UIKit's address for it does
    /// nothing on a Mac.
    private static let systemSettings = URL(
        string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")"
    )

    private func readStatus() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}

/// A group on the Notifications page: its mark, its name, and how much
/// it may say.
private struct GroupLevelRow: View {
    let membership: Membership
    @AppStorage private var level: String

    init(membership: Membership) {
        self.membership = membership
        _level = AppStorage(wrappedValue: NotifySettings.Level.all.rawValue, NotifySettings.levelKey(membership.id))
    }

    var body: some View {
        HStack(spacing: 14) {
            ColourDot(membership.face, size: 32)
            Text(membership.clubName)
                .textStyle(.body)
                .foregroundStyle(Token.text)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text((NotifySettings.Level(rawValue: level) ?? .all).label)
                .textStyle(.subhead)
                .foregroundStyle(Token.textMuted)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Token.textMuted)
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// One group's notifications: everything, replies alone, or nothing.
struct GroupNotificationSettings: View {
    let membership: Membership
    @AppStorage private var level: String

    init(membership: Membership) {
        self.membership = membership
        _level = AppStorage(wrappedValue: NotifySettings.Level.all.rawValue, NotifySettings.levelKey(membership.id))
    }

    var body: some View {
        ShelfPage(title: "Notifications for this group") {
            HStack(spacing: 12) {
                ColourDot(membership.face, size: 32)
                Text(membership.clubName)
                    .font(Token.sans(17, 540))
                    .tracking(-0.14)
                    .foregroundStyle(Token.text)
            }

            PageSection(
                title: "Notify me about",
                footer: "This only changes \(membership.clubName). Your other groups keep their own settings."
            ) {
                RadioRow(title: "All activity", detail: "Replies to my comments and new members", on: level == "all") { level = "all" }
                RadioRow(title: "Replies only", detail: "Only when someone replies to my comment", on: level == "replies") { level = "replies" }
                RadioRow(title: "Nothing", detail: "Mute this group’s notifications", on: level == "nothing") { level = "nothing" }
            }
        }
    }
}
