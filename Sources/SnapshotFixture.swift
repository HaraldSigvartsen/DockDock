import Foundation

/// Made-up data for snapshot runs (never the user's config: snapshot runs use `DOCKDOCK_SUPPORT_DIR`).
///   --docks N        N docks in total (copies of the first, on other edges and with other profiles)
///   --long-names     Dock, Profile and Theme names as long as the app allows (or longer: Norwegian-length stress)
enum SnapshotFixture {
    @MainActor static func apply(_ args: [String] = CommandLine.arguments) {
        let store = Store.shared
        if let i = args.firstIndex(of: "--docks"), i + 1 < args.count, let n = Int(args[i + 1]), n > 1 {
            while store.config.docks.count < min(n, 12) {
                let id = store.addDock()
                store.updateDock(id) { d in
                    let spots: [(DockEdge, DockAlign)] = [(.top, .center), (.left, .center), (.right, .center), (.bottom, .leading),
                                                          (.bottom, .trailing), (.top, .leading), (.top, .trailing), (.floating, .center)]
                    let s = spots[(store.config.docks.count - 2) % spots.count]
                    d.edge = s.0
                    d.align = s.1
                    if store.config.docks.count % 3 == 0 { d.enabled = false }
                }
            }
        }
        if args.contains("--long-names") {
            let long = ["Arbeidsstasjon", "Skjermpresentasjon", "Utviklingsmiljø", "Hjemmekontor", "Mediesenter", "Konferanserom",
                        "Kontrollpanel", "Prosjektstyring"]
            for (i, d) in store.config.docks.enumerated() {
                store.updateDock(d.id) { $0.name = long[i % long.count] + " med langt navn \(i + 1)" }
            }
            for i in store.config.profiles.indices { store.config.profiles[i].name = "Profil for veldig mye arbeid \(i + 1)" }
        }
    }

    /// `--snapshot` fixtures for the first dock: `--edge bottom|left|right|top`, `--icon-size N`, and `--widgets` (apps around
    /// Now Playing and Next Meeting, the case that looked cramped). Never the user's config: snapshot runs use `DOCKDOCK_SUPPORT_DIR`.
    @MainActor static func applyDock(_ args: [String] = CommandLine.arguments) {
        let store = Store.shared
        func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        guard let id = store.config.docks.first?.id else { return }
        store.updateDock(id) { d in
            if let e = value("--edge").flatMap({ DockEdge(rawValue: $0) }) { d.edge = e }
            if let n = value("--icon-size").flatMap(Double.init) { d.iconSize = n; d.magnifiedSize = n * 1.5 }
            d.visibility = .always
            d.showRunning = false
            if let w = value("--wspacing").flatMap({ WidgetSpacing(rawValue: $0) }) { d.widgetSpacing = w }
        }
        if args.contains("--widgets"), let pi = store.config.profiles.indices.first {
            let apps = ["Finder", "Safari", "Mail", "Calendar", "Notes"].map { "/System/Applications/\($0).app" }
            let finder = "/System/Library/CoreServices/Finder.app"
            var items: [DockItem] = [.app(finder)] + apps.dropFirst().prefix(2).map { DockItem.app($0) }
            items += [.widget(.nowPlaying), .widget(.nextEvent)]
            items += apps.suffix(2).map { DockItem.app($0) }
            store.config.profiles[pi].items = items
        }
    }
}
