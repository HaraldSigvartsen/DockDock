import AppKit

/// Back Up Settings… and Restore Settings… in the menu bar menu: the whole setup (docks, profiles, themes, switches) as
/// one JSON file, to move to another Mac or to undo an experiment. Nothing leaves the Mac and nothing needs a permission.
/// The file is an ordinary config.json, so Restore reads it with the same tolerant loader the app starts with.
enum SettingsBackup {
    /// What a backup file holds, for the confirmation.
    struct Summary: Equatable {
        var docks: Int, profiles: Int, items: Int, repaired: Bool
        var text: String {
            "\(docks) dock\(docks == 1 ? "" : "s"), \(profiles) profile\(profiles == 1 ? "" : "s"), \(items) item\(items == 1 ? "" : "s")"
        }
    }

    enum Failure: Error, Equatable {
        case tooBig, notAConfig(String)
        var message: String {
            switch self {
            case .tooBig: return "The file is far too large to be a DockDock backup."
            case .notAConfig(let why): return "That file isn't a DockDock backup (\(why))."
            }
        }
    }

    static func data(for config: Config) -> Data? { Store.encode(config) }

    /// Reads and checks a backup. Anything unreadable inside it is dropped like at launch; a file that isn't a config at all
    /// is refused (the loader would otherwise hand back the defaults and a restore would silently wipe the setup).
    static func parse(_ data: Data) -> Result<(config: Config, summary: Summary), Failure> {
        if data.count > ConfigFiles.maxBytes { return .failure(.tooBig) }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("dockdock-restore-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            let file = tmp.appendingPathComponent("config.json")
            try data.write(to: file)
            // A real config always has a "docks" or "profiles" list (or is a single-dock file with "settings"); `{}` and
            // unrelated JSON would otherwise load as an empty, valid-looking config.
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  obj["docks"] != nil || obj["profiles"] != nil || obj["settings"] != nil else {
                return .failure(.notAConfig("it has no docks or profiles"))
            }
            let load = Store.loadConfig(at: file)
            switch load.outcome {
            case .replaced(let why): return .failure(.notAConfig(why))
            case .fresh: return .failure(.notAConfig("it is empty"))
            case .loaded, .repaired: break
            }
            let c = load.config
            return .success((c, Summary(docks: c.docks.count, profiles: c.profiles.count,
                                        items: c.profiles.reduce(0) { $0 + $1.items.count }, repaired: load.outcome == .repaired)))
        } catch {
            return .failure(.notAConfig(error.localizedDescription))
        }
    }

    /// Where the settings in use are kept before a restore replaces them.
    static var beforeRestoreURL: URL { Store.supportDir.appendingPathComponent("config.before-restore.json") }

    /// Keeps what is in use (as `config.before-restore.json`), then switches to `config`. Returns false when the copy failed,
    /// in which case nothing changed.
    @MainActor @discardableResult
    static func apply(_ config: Config, to store: Store = .shared) -> Bool {
        guard let current = data(for: store.config) else { return false }
        do { try current.write(to: beforeRestoreURL, options: .atomic) } catch { return false }
        // What brings the macOS Dock back belongs to this Mac and its current state, not to the backup.
        var restored = config
        restored.savedSystemDock = store.config.savedSystemDock
        restored.settings.replaceSystemDock = store.config.settings.replaceSystemDock
        store.config = restored
        store.save()
        return true
    }

    static var suggestedName: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return "DockDock settings \(f.string(from: Date())).json"
    }
}

extension AppDelegate {
    @objc func backUpSettingsAction() {
        MainActor.assumeIsolated {
            NSApp.activate(ignoringOtherApps: true)
            let p = NSSavePanel()
            p.title = "Back Up Settings"
            p.message = "Saves your docks, profiles, themes and switches in one file."
            p.allowedContentTypes = [.json]
            p.nameFieldStringValue = SettingsBackup.suggestedName
            guard p.runModal() == .OK, let url = p.url else { return }
            Store.shared.save()
            do {
                guard let data = SettingsBackup.data(for: Store.shared.config) else { throw CocoaError(.fileWriteUnknown) }
                try data.write(to: url, options: .atomic)
            } catch {
                ThemeFiles.warn("Couldn't back up the settings", error.localizedDescription)
            }
        }
    }

    @objc func restoreSettingsAction() {
        MainActor.assumeIsolated {
            NSApp.activate(ignoringOtherApps: true)
            let p = NSOpenPanel()
            p.title = "Restore Settings"
            p.message = "Choose a file made with Back Up Settings."
            p.allowedContentTypes = [.json]
            p.allowsMultipleSelection = false
            p.canChooseDirectories = false
            guard p.runModal() == .OK, let url = p.url else { return }
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
            guard size <= ConfigFiles.maxBytes, let data = try? Data(contentsOf: url) else {
                ThemeFiles.warn("Couldn't restore the settings", "The file couldn't be read.")
                return
            }
            switch SettingsBackup.parse(data) {
            case .failure(let f):
                ThemeFiles.warn("Couldn't restore the settings", f.message)
            case .success(let r):
                let a = NSAlert()
                a.messageText = "Restore these settings?"
                a.informativeText = "The file has \(r.summary.text). It replaces your current docks, profiles and themes. "
                    + "What you have now is kept as config.before-restore.json in DockDock's support folder."
                    + (r.summary.repaired ? " Parts of the file couldn't be read and are left out." : "")
                a.addButton(withTitle: "Restore")
                a.addButton(withTitle: "Cancel")
                guard a.runModal() == .alertFirstButtonReturn else { return }
                if !SettingsBackup.apply(r.config) {
                    ThemeFiles.warn("Couldn't restore the settings", "Your current settings couldn't be copied first, so nothing was changed.")
                }
            }
        }
    }
}
