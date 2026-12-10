import AppKit
import ServiceManagement
import SwiftUI
import UserNotifications

// MARK: - The checklist, as plain data (no AppKit state, so the self-test can feed it made-up answers)

/// What DockDock can use. Every one is optional: the Dock works without any of them.
enum SetupItem: String, CaseIterable, Identifiable {
    case accessibility, notifications, login, hideDock
    var id: String { rawValue }
}

enum NotificationAccess: Equatable {
    case notDetermined, denied, allowed
}

/// What the button on a row does.
enum SetupAction: Equatable {
    case openAccessibilityPane
    case requestNotifications
    case openNotificationsPane
    case enableLogin
    case enableHideDock
}

/// The answers the rows are built from. Read live in the app, injected in tests.
struct SetupState: Equatable {
    var accessibility = false
    var notifications = NotificationAccess.notDetermined
    var login = false
    var hideDock = false
}

struct SetupRow: Equatable, Identifiable {
    let item: SetupItem
    let title: String
    /// What it unlocks, and what still works without it.
    let detail: String
    let on: Bool
    /// Nil once the row is on: nothing left to do.
    let action: SetupAction?
    let button: String?
    var id: SetupItem { item }
}

enum SetupChecklist {
    /// Provisional and ephemeral count as on: notifications arrive.
    static func access(_ s: UNAuthorizationStatus) -> NotificationAccess {
        switch s {
        case .authorized, .provisional, .ephemeral: return .allowed
        case .denied: return .denied
        default: return .notDetermined
        }
    }

    static func rows(_ s: SetupState) -> [SetupRow] {
        [
            SetupRow(item: .accessibility, title: "Accessibility",
                     detail: "Badges, window lists, clear windows",
                     on: s.accessibility,
                     action: s.accessibility ? nil : .openAccessibilityPane, button: s.accessibility ? nil : "Open Settings…"),
            SetupRow(item: .notifications, title: "Notifications",
                     detail: "Tells you about updates",
                     on: s.notifications == .allowed,
                     action: {
                         switch s.notifications {
                         case .allowed: return nil
                         case .notDetermined: return .requestNotifications
                         case .denied: return .openNotificationsPane
                         }
                     }(),
                     button: {
                         switch s.notifications {
                         case .allowed: return nil
                         case .notDetermined: return "Allow…"
                         case .denied: return "Open Settings…"
                         }
                     }()),
            SetupRow(item: .login, title: "Open at login",
                     detail: "Starts with your Mac",
                     on: s.login,
                     action: s.login ? nil : .enableLogin, button: s.login ? nil : "Turn on"),
            SetupRow(item: .hideDock, title: "Hide the macOS Dock",
                     detail: "Only DockDock shows",
                     on: s.hideDock,
                     action: s.hideDock ? nil : .enableHideDock, button: s.hideDock ? nil : "Turn on"),
        ]
    }

    /// The card shrinks to one line only when every row is on.
    static func allSet(_ s: SetupState) -> Bool { rows(s).allSatisfy(\.on) }
}

/// Whether to open Settings by itself at launch. Once ever, and not for someone who already ran an older
/// DockDock (they have the old "asked for Accessibility" mark): they find the card on General.
enum FirstRun {
    static let shownKey = "onboardingShown"
    static let oldInstallKey = "askedAccessibility"

    static func shouldShow(shown: Bool, oldInstall: Bool) -> Bool { !shown && !oldInstall }

    /// True exactly once per install; remembers that it answered.
    static func consume(_ d: UserDefaults = .standard) -> Bool {
        let show = shouldShow(shown: d.bool(forKey: shownKey), oldInstall: d.bool(forKey: oldInstallKey))
        if !d.bool(forKey: shownKey) { d.set(true, forKey: shownKey) }
        return show
    }
}

// MARK: - Opening the right place

enum SetupLinks {
    /// The pane id stayed `com.apple.preference.security` when System Settings renamed the section (it reads
    /// "Enhetskontroll og datatilgang" in Norwegian on newer macOS), so one URL works on both; the plain
    /// Privacy & Security pane and the app itself are the fallbacks.
    static let accessibility = [
        "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
        "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
        "x-apple.systempreferences:com.apple.preference.security",
    ]
    static let notifications = [
        "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
        "x-apple.systempreferences:com.apple.preference.notifications",
    ]

    /// Opens the first link macOS accepts, else System Settings itself.
    static func open(_ links: [String]) {
        for s in links {
            if let url = URL(string: s), NSWorkspace.shared.open(url) { return }
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }
}

// MARK: - Live state

/// Reads the real answers and refreshes them when DockDock becomes the active app again (after a trip to System
/// Settings). No timer: nothing runs while nothing changes.
@MainActor
final class SetupModel: ObservableObject {
    static let shared = SetupModel()
    @Published private(set) var notifications = NotificationAccess.notDetermined
    /// "Details" on the collapsed "All set" line.
    @Published var expanded = false

    private init() {
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        // macOS announces a change to the Accessibility list (someone ticked or unticked DockDock in System Settings), so
        // the row turns green while Settings is still on screen next to System Settings. The change lands a moment later.
        if !AppDelegate.isToolRun {
            DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.accessibility.api"), object: nil,
                                                                queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { self?.refresh() } }
            }
        }
        refresh()
    }

    func refresh() {
        BadgeMonitor.shared.poll()
        LoginModel.shared.refresh()
        // Tool runs (snapshots, self-test) never talk to the notification centre.
        guard !AppDelegate.isToolRun else { return }
        Task {
            let s = await UNUserNotificationCenter.current().notificationSettings()
            self.notifications = SetupChecklist.access(s.authorizationStatus)
        }
    }

    func perform(_ action: SetupAction) {
        switch action {
        case .openAccessibilityPane: BadgeMonitor.shared.requestAccess()
        case .openNotificationsPane: SetupLinks.open(SetupLinks.notifications)
        case .requestNotifications:
            Task {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                self.refresh()
            }
        case .enableLogin: LoginModel.shared.set(true)
        case .enableHideDock:
            Store.shared.config.settings.replaceSystemDock = true
            SystemDock.hide()
        }
    }
}

// MARK: - The card

struct SetupCard: View {
    @ObservedObject var model = SetupModel.shared
    @ObservedObject var store = Store.shared
    @ObservedObject var login = LoginModel.shared
    @ObservedObject var badges = BadgeMonitor.shared

    private var state: SetupState {
        SetupState(accessibility: badges.trusted, notifications: model.notifications,
                   login: login.enabled, hideDock: store.settings.replaceSystemDock)
    }

    var body: some View {
        let rows = SetupChecklist.rows(state)
        let done = SetupChecklist.allSet(state)
        if done && !model.expanded {
            Card {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title3)
                    Text("All set").fontWeight(.medium)
                    Spacer()
                    Button("Details") { model.expanded = true }.controlSize(.small)
                }
                .padding(.vertical, 10)
            }
        } else {
            Card(title: "Get set up", accessory: {
                // Every row is on and the list was opened with Details: Hide puts it back to the one line.
                if done { Button("Hide") { model.expanded = false }.controlSize(.small) }
            }) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                    SetupRowView(row: r, last: i == rows.count - 1) { model.perform($0) }
                }
            }
        }
    }
}

private struct SetupRowView: View {
    let row: SetupRow
    let last: Bool
    let perform: (SetupAction) -> Void
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: row.on ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(row.on ? Color.green : Color.secondary)
                    .font(.title3)
                    .accessibilityLabel(row.on ? "On" : "Off")
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                    Text(row.detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                if let action = row.action, let button = row.button {
                    Button(button) { perform(action) }
                }
            }
            .padding(.vertical, 8)
            if !last { Divider().opacity(0.6) }
        }
    }
}
