import AppKit
import CryptoKit
import Security
import UserNotifications

/// Keeps DockDock up to date from its GitHub releases, the way Sparkle-style Mac apps do.
///
/// - Once a day (when turned on), and from "Check for Updates…", it asks GitHub for the latest release.
/// - A newer version shows an alert: Install and Relaunch, Later, or Skip This Version.
/// - Installing downloads the release zip, checks it against the SHA-256 that GitHub lists for it, unpacks it, and
///   only accepts the app inside when its code signature is valid and meets this copy's own designated requirement:
///   same bundle id, same signing certificate. That keeps Accessibility granted across the update, and nobody
///   else's build can be installed this way. Then it swaps the app bundle and relaunches.
/// - Homebrew installs work too: the cask says `auto_updates true`, so brew leaves updating to the app.
///
/// Nothing is sent but the request for the release (with "DockDock/<version>" as user agent). Never runs in
/// tool runs (self-test, snapshots).
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()
    nonisolated static let repo = "HaraldSigvartsen/DockDock"
    nonisolated static let assetPrefix = "DockDock-"

    struct Release: Equatable {
        let version: String
        let notes: String
        let page: URL
        let zip: URL
        /// Lowercase hex, when GitHub lists a digest for the asset.
        let sha256: String?
    }

    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        case installing
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var lastCheck: Date?
    @Published var automatic: Bool {
        didSet { UserDefaults.standard.set(automatic, forKey: Keys.automatic) }
    }

    private enum Keys {
        static let automatic = "updatesAutomatic"
        static let lastCheck = "updatesLastCheck"
        static let skipped = "updatesSkippedVersion"
        static let notified = "updatesNotifiedVersion"
    }

    private var timer: Timer?

    private init() {
        automatic = UserDefaults.standard.object(forKey: Keys.automatic) as? Bool ?? true
        lastCheck = UserDefaults.standard.object(forKey: Keys.lastCheck) as? Date
    }

    nonisolated static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Starts the daily check: shortly after launch, then hourly looks whether a day has passed.
    func start() {
        guard !AppDelegate.isToolRun, timer == nil else { return }
        UpdateNotifier.shared.start()
        // Pretend an update is waiting, to look at the menu bar badge and menu item: DOCKDOCK_FAKE_UPDATE=9.9 open ...
        if let v = ProcessInfo.processInfo.environment["DOCKDOCK_FAKE_UPDATE"], !v.isEmpty {
            let page = URL(string: "https://github.com/\(Self.repo)/releases")!
            status = .available(Release(version: v, notes: "Test update.", page: page, zip: page, sha256: nil))
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.checkIfDue() }
        let t = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkIfDue() }
        }
        t.tolerance = 300
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func checkIfDue() {
        guard automatic, status != .checking, status != .installing else { return }
        if let last = lastCheck, Date().timeIntervalSince(last) < 23 * 3600 { return }
        Task { await check(userInitiated: false) }
    }

    /// Asks GitHub for the latest release. Automatic checks stay quiet unless there's an update that wasn't skipped;
    /// a check the user asked for always answers.
    func check(userInitiated: Bool) async {
        guard !AppDelegate.isToolRun, status != .checking, status != .installing else { return }
        status = .checking
        do {
            let release = try await Self.fetchLatest()
            lastCheck = Date()
            UserDefaults.standard.set(lastCheck, forKey: Keys.lastCheck)
            guard Self.isNewer(release.version, than: Self.currentVersion) else {
                status = .upToDate
                if userInitiated { inform("You’re up to date", "DockDock \(Self.currentVersion) is the newest version.") }
                return
            }
            status = .available(release)
            let skipped = UserDefaults.standard.string(forKey: Keys.skipped)
            if userInitiated {
                offer(release)
            } else if skipped != release.version {
                await announce(release)
            }
        } catch {
            status = .failed(error.localizedDescription)
            if userInitiated { inform("Couldn’t check for updates", error.localizedDescription) }
        }
    }

    // MARK: Asking

    /// An automatic check found an update: a notification with an Install button, once per version. Without
    /// notification permission it's the alert instead. Either way the menu bar icon keeps showing the update.
    private func announce(_ r: Release) async {
        guard UserDefaults.standard.string(forKey: Keys.notified) != r.version else { return }
        UserDefaults.standard.set(r.version, forKey: Keys.notified)
        if await UpdateNotifier.shared.post(r) { return }
        offerOutsideFullScreen(r)
    }

    /// The alert activates DockDock, which would pull someone out of a full-screen app; it waits until none is on screen.
    private func offerOutsideFullScreen(_ r: Release) {
        guard FullScreenWatch.shared.anyFullScreen else { offer(r); return }
        var token: NSObjectProtocol?
        token = NotificationCenter.default.addObserver(forName: FullScreenWatch.didChange, object: nil, queue: .main) { [weak self] _ in
            guard !FullScreenWatch.shared.anyFullScreen else { return }
            if let t = token { NotificationCenter.default.removeObserver(t) }
            Task { @MainActor in self?.offer(r) }
        }
    }

    func offer(_ r: Release) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "DockDock \(r.version) is available"
        a.informativeText = "You have \(Self.currentVersion). " + Self.plainNotes(r.notes)
        a.addButton(withTitle: "Install and Relaunch")
        a.addButton(withTitle: "Later")
        a.addButton(withTitle: "Skip This Version")
        switch a.runModal() {
        case .alertFirstButtonReturn: Task { await install(r) }
        case .alertThirdButtonReturn: UserDefaults.standard.set(r.version, forKey: Keys.skipped)
        default: break
        }
    }

    private func inform(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    // MARK: Installing

    func install(_ r: Release) async {
        guard status != .installing else { return }
        status = .installing
        let target = Bundle.main.bundleURL
        do {
            let (newApp, work) = try await Self.downloadAndVerify(r, replacing: target)
            _ = try FileManager.default.replaceItemAt(target, withItemAt: newApp)
            try? FileManager.default.removeItem(at: work)
            Self.relaunch(target)
        } catch {
            status = .failed(error.localizedDescription)
            inform("DockDock couldn’t update", error.localizedDescription
                   + "\n\nYou can download it from GitHub, or with Homebrew: brew upgrade --cask dockdock")
        }
    }

    struct UpdateError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
        init(_ m: String) { message = m }
    }

    nonisolated static func fetchLatest() async throws -> Release {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("DockDock/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw UpdateError("GitHub answered with status \((resp as? HTTPURLResponse)?.statusCode ?? 0).")
        }
        guard let r = parseRelease(data) else { throw UpdateError("The latest release has no DockDock download.") }
        return r
    }

    /// Reads GitHub's "latest release" JSON. The download must be the release's DockDock-<version>.zip on github.com.
    nonisolated static func parseRelease(_ data: Data) -> Release? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let assets = json["assets"] as? [[String: Any]] else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard let asset = assets.first(where: { ($0["name"] as? String) == "\(assetPrefix)\(version).zip" }),
              let link = asset["browser_download_url"] as? String, let zip = URL(string: link),
              zip.scheme == "https", zip.host == "github.com" else { return nil }
        var sha: String?
        if let d = asset["digest"] as? String, d.hasPrefix("sha256:") { sha = String(d.dropFirst(7)).lowercased() }
        let page = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? URL(string: "https://github.com/\(repo)/releases")!
        return Release(version: version, notes: json["body"] as? String ?? "", page: page, zip: zip, sha256: sha)
    }

    /// "2.10" is newer than "2.9"; missing parts count as 0.
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// The release notes as a short plain paragraph for the alert.
    nonisolated static func plainNotes(_ md: String) -> String {
        // The install instructions at the end of the release page mean nothing to someone who's updating.
        let whatsNew = md.range(of: "\n## Install").map { String(md[..<$0.lowerBound]) } ?? md
        let lines = whatsNew.split(separator: "\n").map { line -> String in
            var l = line.trimmingCharacters(in: .whitespaces)
            while l.hasPrefix("#") { l.removeFirst() }
            if l.hasPrefix("- ") || l.hasPrefix("* ") { l = "• " + l.dropFirst(2) }
            return l.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
                .trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        let text = lines.joined(separator: "\n")
        return text.count > 700 ? String(text.prefix(697)) + "…" : text
    }

    /// Downloads, checks and unpacks the release next to `target` (same volume, so the swap is a rename).
    /// Returns the verified DockDock.app and the work folder it's in (removed once the app is moved out).
    nonisolated static func downloadAndVerify(_ r: Release, replacing target: URL) async throws -> (app: URL, work: URL) {
        let fm = FileManager.default
        guard fm.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
            throw UpdateError("DockDock is in a folder you can’t write to (\(target.deletingLastPathComponent().path)).")
        }
        let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
        do { return (try await fetchAndCheck(r, into: work), work) } catch { try? fm.removeItem(at: work); throw error }
    }

    private nonisolated static func fetchAndCheck(_ r: Release, into work: URL) async throws -> URL {
        let fm = FileManager.default
        var req = URLRequest(url: r.zip)
        req.setValue("DockDock/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 120
        let (tmp, resp) = try await URLSession.shared.download(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError("The download failed.") }
        let zip = work.appendingPathComponent("update.zip")
        try fm.moveItem(at: tmp, to: zip)

        if let expected = r.sha256 {
            let digest = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
            guard digest == expected else { throw UpdateError("The download doesn’t match the release’s checksum.") }
        }

        let out = work.appendingPathComponent("unpacked")
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path])
        let app = out.appendingPathComponent("DockDock.app")
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              let v = info["CFBundleShortVersionString"] as? String, v == r.version else {
            throw UpdateError("The download isn’t DockDock \(r.version).")
        }
        try verifySignature(app)
        // Downloads from this app aren't quarantined, but a zip made on another Mac could carry the flag inside.
        try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
        return app
    }

    /// The new app must be validly signed and meet the running app's designated requirement (same id, same
    /// certificate). A locally built, ad-hoc signed copy can't update itself this way.
    nonisolated static func verifySignature(_ app: URL) throws {
        var me: SecCode?, meStatic: SecStaticCode?, requirement: SecRequirement?, newCode: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &meStatic) == errSecSuccess, let meStatic,
              SecCodeCopyDesignatedRequirement(meStatic, [], &requirement) == errSecSuccess, let requirement else {
            throw UpdateError("This copy of DockDock has no usable signature, so it can’t check an update.")
        }
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &newCode) == errSecSuccess, let newCode else {
            throw UpdateError("The update couldn’t be read.")
        }
        var err: Unmanaged<CFError>?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidityWithErrors(newCode, flags, requirement, &err) == errSecSuccess else {
            throw UpdateError("The update isn’t signed like this copy of DockDock, so it wasn’t installed.")
        }
    }

    private nonisolated static func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateError("\(URL(fileURLWithPath: tool).lastPathComponent) failed.") }
    }

    /// `DockDock --updater-dry-run <folder>`: fetches the latest release, downloads, checks and unpacks it as if
    /// replacing <folder>/DockDock.app, then checks that a tampered copy is refused. Replaces nothing.
    nonisolated static func dryRun(into dir: URL) {
        Task {
            do {
                let r = try await fetchLatest()
                print("latest \(r.version), sha256 \(r.sha256 ?? "none"), newer than \(currentVersion): \(isNewer(r.version, than: currentVersion))")
                let target = dir.appendingPathComponent("DockDock.app")
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                let (app, work) = try await downloadAndVerify(r, replacing: target)
                print("verified: \(app.lastPathComponent) \(r.version), signature ok")
                let plist = app.appendingPathComponent("Contents/Info.plist")
                var data = try Data(contentsOf: plist)
                data.append(0x20)
                try data.write(to: plist)
                do { try verifySignature(app); print("tampered copy: ACCEPTED (bad)") } catch { print("tampered copy: refused") }
                try? FileManager.default.removeItem(at: work)
                exit(0)
            } catch {
                print("dry run failed: \(error.localizedDescription)")
                exit(1)
            }
        }
    }

    /// `DockDock --updater-notify-test`: posts the update notification for a made-up version 9.9 and exits.
    /// Clicking it does nothing. Asks for notification permission the first time, like a real update would.
    static func notifyTest() {
        UpdateNotifier.shared.inert = true
        UpdateNotifier.shared.start()
        let r = Release(version: "9.9", notes: "", page: URL(string: "https://github.com/\(repo)/releases")!,
                        zip: URL(string: "https://github.com/\(repo)/releases")!, sha256: nil)
        Task {
            let ok = await UpdateNotifier.shared.post(r)
            print("notification posted: \(ok)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { exit(ok ? 0 : 1) }
        }
    }

    /// Opens the new copy once this one has quit.
    private static func relaunch(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"",
                       "relaunch", String(getpid()), app.path]
        try? p.run()
        NSApp.terminate(nil)
    }
}

/// The notification that says an update is ready. Click it for the alert with the release notes, or press
/// Install and Relaunch right in the banner.
@MainActor
final class UpdateNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = UpdateNotifier()
    /// Test runs show the notification but don't act on clicks.
    var inert = false
    private let installAction = "install"

    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let install = UNNotificationAction(identifier: installAction, title: "Install and Relaunch", options: [.foreground])
        center.setNotificationCategories([UNNotificationCategory(identifier: "update", actions: [install],
                                                                 intentIdentifiers: [])])
    }

    /// Posts the notification; false when notifications aren't allowed (the first call asks for permission).
    func post(_ r: Updater.Release) async -> Bool {
        let center = UNUserNotificationCenter.current()
        var settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            settings = await center.notificationSettings()
        }
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return false }
        let content = UNMutableNotificationContent()
        content.title = "DockDock \(r.version) is available"
        content.body = "You have \(Updater.currentVersion). Click to see what's new, or install it now."
        content.categoryIdentifier = "update"
        let request = UNNotificationRequest(identifier: "app.dockdock.update", content: content, trigger: nil)
        do { try await center.add(request) } catch { return false }
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        Task { @MainActor in
            if !self.inert, case .available(let r) = Updater.shared.status {
                if action == self.installAction { await Updater.shared.install(r) } else { Updater.shared.offer(r) }
            }
        }
        completionHandler()
    }
}
