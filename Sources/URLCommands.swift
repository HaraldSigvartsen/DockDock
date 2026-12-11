import AppKit
import SwiftUI
import os

private let urlLog = Logger(subsystem: "app.dockdock.mac", category: "urlcommands")

// MARK: - dockdock:// links
//
// CoolDock lets profiles be switched from a link, a Shortcuts action or a Focus filter. DockDock gets the same reach with
// a small URL scheme and no permission: Shortcuts' "Open URL", a Focus automation, a script (`open dockdock://profile/Work`),
// a bookmark or Alfred can drive it.
//
//   dockdock://profile/<name>      switch to the profile with that name (case ignored)
//   dockdock://profile/<number>    the Nth profile, counting from 1
//   dockdock://profile/next        or previous
//   dockdock://profile/Work?dock=Left   only the dock named "Left" (otherwise the dock under the pointer, else the first)
//   dockdock://toggle              show or hide the docks, like ⌃⌥⌘D
//
// Nothing else is reachable this way. Off: Settings ▸ General ▸ Allow dockdock:// links.

enum DockURLCommand: Equatable {
    enum ProfileRef: Equatable { case name(String), number(Int), next, previous }
    case profile(ProfileRef, dock: String?)
    case toggleDocks
}

enum DockURL {
    static let scheme = "dockdock"

    static func parse(_ url: URL) -> DockURLCommand? {
        guard url.scheme?.lowercased() == scheme,
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false), let host = c.host?.lowercased() else { return nil }
        switch host {
        case "toggle":
            return .toggleDocks
        case "profile":
            // dockdock://profile/Work Evening (percent-decoded by URLComponents.path)
            var arg = c.path
            if arg.hasPrefix("/") { arg.removeFirst() }
            arg = arg.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !arg.isEmpty, arg.count <= 60 else { return nil }
            let dock = c.queryItems?.first { $0.name == "dock" }?.value.flatMap { $0.isEmpty ? nil : $0 }
            switch arg.lowercased() {
            case "next": return .profile(.next, dock: dock)
            case "previous", "prev": return .profile(.previous, dock: dock)
            default:
                if let n = Int(arg), n >= 1, n <= 9 { return .profile(.number(n), dock: dock) }
                return .profile(.name(arg), dock: dock)
            }
        default:
            return nil
        }
    }

    /// Which profile (index into `names`) a reference means. A name wins over a number ("2024" can be a profile's name).
    static func profileIndex(_ ref: DockURLCommand.ProfileRef, names: [String], current: Int) -> Int? {
        guard !names.isEmpty else { return nil }
        switch ref {
        case .name(let n):
            let key = n.lowercased()
            return names.firstIndex { $0.lowercased() == key }
        case .number(let i): return i - 1 < names.count ? i - 1 : nil
        case .next: return (current + 1) % names.count
        case .previous: return (current - 1 + names.count) % names.count
        }
    }
}

enum DockURLHandler {
    @MainActor private static var lastToggle = Date.distantPast
    static let toggleMinInterval: TimeInterval = 1

    @MainActor static func handle(_ urls: [URL]) {
        guard Store.shared.settings.allowURLCommands else {
            urlLog.info("ignored \(urls.count, privacy: .public) link(s): turned off in Settings")
            return
        }
        for url in urls {
            guard let cmd = DockURL.parse(url) else { urlLog.info("ignored an unknown link"); continue }
            run(cmd)
        }
    }

    @MainActor private static func run(_ cmd: DockURLCommand) {
        switch cmd {
        case .toggleDocks:
            // A looping Shortcut or a page opening the link over and over must not flicker the docks.
            let now = Date()
            guard now.timeIntervalSince(lastToggle) >= toggleMinInterval else { urlLog.info("toggle ignored: too soon after the last one"); return }
            lastToggle = now
            AppDelegate.shared?.toggleAllDocks()
            urlLog.info("toggle")
        case .profile(let ref, let dockName):
            let store = Store.shared
            let docks = store.config.docks
            let target: UUID?
            if let dockName {
                target = docks.first { $0.name.lowercased() == dockName.lowercased() }?.id
                guard target != nil else { urlLog.info("no dock named like that"); return }
                guard docks.first(where: { $0.id == target })?.allowProfileSwitch == true else { urlLog.info("that dock doesn't switch profiles"); return }
            } else {
                target = AppDelegate.shared?.profileTarget() ?? docks.first?.id
            }
            let names = store.config.profiles.map(\.name)
            guard let i = DockURL.profileIndex(ref, names: names, current: store.profileIndex(forDock: target)) else {
                urlLog.info("no such profile"); return
            }
            withAnimation(.spring(duration: 0.3)) { store.setProfile(store.config.profiles[i].id, forDock: target) }
            urlLog.info("profile \(i + 1, privacy: .public) on \(target == nil ? "default" : "a dock", privacy: .public)")
        }
    }
}
