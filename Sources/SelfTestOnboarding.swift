import AppKit
import UserNotifications

/// Self-test checks for first-run checklist. Called from `SelfTest.run`; add checks here, not in SelfTest.swift, so that
/// features built side by side don't collide there. `check(ok, message)` prints ok/FAIL like every other check.
enum SelfTestOnboarding {
    static func run(_ check: (Bool, String) -> Void) {
        func row(_ s: SetupState, _ i: SetupItem) -> SetupRow { SetupChecklist.rows(s).first { $0.item == i }! }
        let off = SetupState()
        let on = SetupState(accessibility: true, notifications: .allowed, login: true, hideDock: true)

        check(SetupChecklist.rows(off).map(\.item) == SetupItem.allCases && SetupItem.allCases.count == 4,
              "checklist: one row each for Accessibility, notifications, login and the macOS Dock")
        check(SetupChecklist.rows(off).allSatisfy { !$0.on && $0.action != nil && $0.button != nil && !$0.detail.isEmpty },
              "checklist: everything off gives off rows that each have a sentence and a button")
        check(SetupChecklist.rows(on).allSatisfy { $0.on && $0.action == nil && $0.button == nil },
              "checklist: everything on gives on rows without a button")
        check(!SetupChecklist.allSet(off) && SetupChecklist.allSet(on), "checklist: 'All set' only when every row is on")
        for item in SetupItem.allCases {
            var s = on
            switch item {
            case .accessibility: s.accessibility = false
            case .notifications: s.notifications = .denied
            case .login: s.login = false
            case .hideDock: s.hideDock = false
            }
            check(!SetupChecklist.allSet(s) && SetupChecklist.rows(s).filter { !$0.on }.map(\.item) == [item],
                  "checklist: only \(item.rawValue) off keeps the card open and marks just that row")
        }

        // Each button goes to the right place.
        check(row(off, .accessibility).action == .openAccessibilityPane, "checklist: Accessibility button opens its pane")
        check(row(off, .login).action == .enableLogin && row(off, .hideDock).action == .enableHideDock,
              "checklist: login and macOS Dock buttons turn their setting on")
        var asked = off; asked.notifications = .notDetermined
        var denied = off; denied.notifications = .denied
        check(row(asked, .notifications).action == .requestNotifications && row(asked, .notifications).on == false,
              "checklist: notifications not yet asked -> button requests permission")
        check(row(denied, .notifications).action == .openNotificationsPane && row(denied, .notifications).on == false,
              "checklist: notifications denied -> button opens the pane (a second request would do nothing)")
        check(SetupChecklist.access(.authorized) == .allowed && SetupChecklist.access(.provisional) == .allowed
              && SetupChecklist.access(.denied) == .denied && SetupChecklist.access(.notDetermined) == .notDetermined,
              "checklist: notification status maps to on / denied / not asked")

        // The Accessibility links: the id that works on old and new System Settings comes first, with fallbacks after.
        check(SetupLinks.accessibility.first?.hasSuffix("com.apple.preference.security?Privacy_Accessibility") == true
              && SetupLinks.accessibility.count >= 2 && SetupLinks.accessibility.allSatisfy { URL(string: $0) != nil }
              && SetupLinks.notifications.allSatisfy { URL(string: $0) != nil },
              "checklist: settings links parse and have fallbacks")

        // First run: once per install, never for someone who already ran an older DockDock, never twice.
        check(FirstRun.shouldShow(shown: false, oldInstall: false), "first run: a fresh install shows the card")
        check(!FirstRun.shouldShow(shown: true, oldInstall: false), "first run: not again once shown")
        check(!FirstRun.shouldShow(shown: false, oldInstall: true), "first run: not for an upgrade from an older DockDock")
        let name = "dockdock.selftest.onboarding.\(UUID().uuidString)"
        if let d = UserDefaults(suiteName: name) {
            let a = FirstRun.consume(d), b = FirstRun.consume(d)
            check(a && !b && d.bool(forKey: "onboardingShown"), "first run: consume answers yes once and sets onboardingShown")
            let name2 = name + ".old"
            if let d2 = UserDefaults(suiteName: name2) {
                d2.set(true, forKey: "askedAccessibility")
                check(!FirstRun.consume(d2) && d2.bool(forKey: "onboardingShown"), "first run: an older install is marked without showing")
                d2.removePersistentDomain(forName: name2)
            }
            d.removePersistentDomain(forName: name)
        }
    }
}
