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
        Self.removeLeftovers()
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
        let before = status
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
            let why = Self.friendly(error)
            // A quiet daily check that can't reach GitHub (offline, rate limited) must not make a known update vanish
            // from the menu bar; Check Now tells the person what went wrong.
            if !userInitiated, case .available = before { status = before } else { status = .failed(why) }
            if userInitiated { inform("Couldn’t check for updates", why) }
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
        final class Token: @unchecked Sendable { var observer: NSObjectProtocol? }   // set once, read on the main queue
        let token = Token()
        token.observer = NotificationCenter.default.addObserver(forName: FullScreenWatch.didChange, object: nil, queue: .main) { [weak self] _ in
            guard !FullScreenWatch.shared.anyFullScreen else { return }
            if let t = token.observer { NotificationCenter.default.removeObserver(t) }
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
            try Self.checkTarget(target)
            let (newApp, work) = try await Self.downloadAndVerify(r, replacing: target)
            defer { try? FileManager.default.removeItem(at: work) }
            // The old copy stays next to the new one until the new one has been checked in its final place, and comes
            // back if that check fails.
            try Self.swap(target: target, with: newApp, expectedVersion: r.version)
            guard Self.relaunch(target) else {
                status = .idle
                inform("DockDock \(r.version) is installed", "Quit DockDock and open it again to finish the update.")
                return
            }
        } catch {
            // Back to "update available", so Install and Relaunch is still there to try again.
            status = .available(r)
            inform("DockDock couldn’t update", Self.friendly(error)
                   + "\n\nNothing was changed. Try again, download it from GitHub, or use Homebrew: brew upgrade --cask dockdock")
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
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw UpdateError(statusMessage(code)) }
        guard data.count < 2_000_000, (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else {
            throw UpdateError("GitHub’s answer couldn’t be read. Try again later.")
        }
        guard let r = parseRelease(data) else { throw UpdateError("The latest release has no DockDock download.") }
        return r
    }

    /// What a GitHub status code means to the person.
    nonisolated static func statusMessage(_ code: Int) -> String {
        switch code {
        case 403, 429: return "GitHub is limiting requests right now. Try again in a while."
        case 404: return "No DockDock release was found on GitHub."
        case 500...599: return "GitHub is having trouble right now (status \(code)). Try again later."
        default: return "GitHub answered with status \(code)."
        }
    }

    /// An error as one plain sentence: offline and timeouts say so instead of the system's wording.
    nonisolated static func friendly(_ error: Error) -> String {
        if let e = error as? UpdateError { return e.message }
        if let u = error as? URLError {
            switch u.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .cannotFindHost, .cannotConnectToHost,
                 .dnsLookupFailed, .internationalRoamingOff:
                return "DockDock couldn’t reach GitHub. Check your internet connection."
            case .timedOut: return "GitHub didn’t answer in time. Try again later."
            default: break
            }
        }
        return error.localizedDescription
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

    /// Why DockDock can't replace itself where it is, or nil. A copy opened straight from a disk image, from Downloads
    /// (macOS runs those from a temporary read-only copy, "app translocation") or from a read-only drive has nowhere to
    /// write the new version; saying so beats failing halfway.
    nonisolated static func installProblem(path: String, parentWritable: Bool, onReadOnlyVolume: Bool) -> String? {
        if path.contains("/AppTranslocation/") {
            return "macOS is running DockDock from a temporary read-only copy, because it was opened straight from Downloads or a disk image. Move DockDock to your Applications folder, open it from there, and update again."
        }
        if onReadOnlyVolume {
            return "DockDock is running from a read-only disk (a disk image, probably). Drag it to your Applications folder, open that copy, and update again."
        }
        if !parentWritable {
            let folder = URL(fileURLWithPath: path).deletingLastPathComponent().path
            return "DockDock is in a folder you can’t write to (\(folder)). Move it to your Applications folder, or update with Homebrew."
        }
        return nil
    }

    /// The running copy must still be where it started, be DockDock, and be somewhere an update can go.
    nonisolated static func checkTarget(_ target: URL) throws {
        let fm = FileManager.default
        let info = NSDictionary(contentsOf: target.appendingPathComponent("Contents/Info.plist"))
        guard fm.fileExists(atPath: target.path), info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
            throw UpdateError("DockDock was moved, renamed or deleted while it was running. Quit it, open it from where it is now, and update from there.")
        }
        let parent = target.deletingLastPathComponent()
        let readOnly = (try? parent.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
        if let problem = installProblem(path: target.path, parentWritable: fm.isWritableFile(atPath: parent.path), onReadOnlyVolume: readOnly) {
            throw UpdateError(problem)
        }
    }

    /// Downloads, checks and unpacks the release next to `target` (same volume, so the swap is a rename).
    /// Returns the verified DockDock.app and the work folder it's in (removed once the app is moved out).
    nonisolated static func downloadAndVerify(_ r: Release, replacing target: URL) async throws -> (app: URL, work: URL) {
        let fm = FileManager.default
        let parent = target.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parent.path) else {
            throw UpdateError("DockDock is in a folder you can’t write to (\(parent.path)).")
        }
        // A release is a few MB; unpacking it and keeping the old copy needs room for both.
        if let free = (try? parent.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage,
           free < minimumFreeBytes {
            throw UpdateError("There isn’t enough free disk space to update (about \(minimumFreeBytes / 1_000_000) MB are needed).")
        }
        let work: URL
        do { work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true) }
        catch { throw UpdateError("DockDock couldn’t make room to unpack the update: \(error.localizedDescription)") }
        do { return (try await fetchAndCheck(r, into: work), work) } catch { try? fm.removeItem(at: work); throw error }
    }

    nonisolated static let minimumFreeBytes: Int64 = 150_000_000
    nonisolated static let maxDownloadBytes: Int64 = 400_000_000

    private nonisolated static func fetchAndCheck(_ r: Release, into work: URL) async throws -> URL {
        let fm = FileManager.default
        var req = URLRequest(url: r.zip)
        req.setValue("DockDock/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 120
        let (tmp, resp) = try await URLSession.shared.download(for: req)
        defer { try? fm.removeItem(at: tmp) }   // gone already once moved; removes a rejected download
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError("The download failed. Try again later.") }
        let zip = work.appendingPathComponent("update.zip")
        let size = ((try? fm.attributesOfItem(atPath: tmp.path))?[.size] as? NSNumber)?.int64Value ?? 0
        // (A connection that drops mid-download makes URLSession throw; the checksum and signature catch the rest.)
        guard size > 0, size <= maxDownloadBytes else { throw UpdateError("The download isn’t a DockDock update.") }
        do { try fm.moveItem(at: tmp, to: zip) } catch { throw UpdateError("DockDock couldn’t save the download: \(error.localizedDescription)") }

        if let expected = r.sha256 {
            let digest = SHA256.hash(data: try Data(contentsOf: zip, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
            guard digest == expected else { throw UpdateError("The download doesn’t match the release’s checksum, so it wasn’t installed. Try again.") }
        }

        let out = work.appendingPathComponent("unpacked")
        do { try run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path]) }
        catch { throw UpdateError("The download couldn’t be unpacked (\((error as? UpdateError)?.message ?? error.localizedDescription)). The disk may be full.") }
        let app = out.appendingPathComponent("DockDock.app")
        // A symlink in place of the app would let the checks below look at one thing and install another.
        if (try? app.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            throw UpdateError("The download isn’t DockDock \(r.version).")
        }
        try checkVersion(app, is: r.version)
        try verifySignature(app)
        // Downloads from this app aren't quarantined, but a zip made on another Mac could carry the flag inside.
        try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
        return app
    }

    /// The bundle at `app` is DockDock (same id as this copy) in the version we asked for.
    nonisolated static func checkVersion(_ app: URL, is version: String) throws {
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              let v = info["CFBundleShortVersionString"] as? String, v == version else {
            throw UpdateError("The download isn’t DockDock \(version).")
        }
    }

    /// Puts `newApp` where `target` is. The old copy is kept (next to it, as DockDock-previous-<version>.app) until the
    /// new one has been checked in place; if that check fails, or the swap itself does, the old one is back and nothing
    /// has changed.
    nonisolated static func swap(target: URL, with newApp: URL, expectedVersion: String) throws {
        let fm = FileManager.default
        let backup = target.deletingLastPathComponent().appendingPathComponent(previousName(currentVersion))
        try? fm.removeItem(at: backup)   // left by an attempt that was cut off
        do {
            _ = try fm.replaceItemAt(target, withItemAt: newApp, backupItemName: backup.lastPathComponent,
                                     options: [.withoutDeletingBackupItem])
        } catch {
            if !fm.fileExists(atPath: target.path), fm.fileExists(atPath: backup.path) { try? fm.moveItem(at: backup, to: target) }
            throw UpdateError("The new version couldn’t be put in place (\(error.localizedDescription)).")
        }
        do {
            try checkVersion(target, is: expectedVersion)
            try verifySignature(target)
        } catch {
            if fm.fileExists(atPath: backup.path) {
                try? fm.removeItem(at: target)
                if (try? fm.moveItem(at: backup, to: target)) != nil {
                    throw UpdateError("The new version didn’t check out after it was installed, so the old one was put back.")
                }
            }
            throw UpdateError("The new version didn’t check out after it was installed. Download DockDock again from GitHub.")
        }
        try? fm.removeItem(at: backup)
    }

    nonisolated static func previousName(_ version: String) -> String { "DockDock-previous-\(version).app" }

    /// Removes the old copy a cut-off update left next to the app.
    nonisolated static func removeLeftovers(next to: URL = Bundle.main.bundleURL) {
        let fm = FileManager.default
        let dir = to.deletingLastPathComponent()
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where name.hasPrefix("DockDock-previous-") && name.hasSuffix(".app") {
            let url = dir.appendingPathComponent(name)
            if NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier {
                try? fm.removeItem(at: url)
            }
        }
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
        let err = Pipe()
        p.standardError = err
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        let text = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            let why = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160)
            throw UpdateError("\(URL(fileURLWithPath: tool).lastPathComponent) failed" + (why.isEmpty ? "" : ": \(why)"))
        }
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

    /// Opens the new copy once this one has quit. False (and this copy keeps running) when the helper couldn't start.
    private static func relaunch(_ app: URL) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Waits for this process to end (at most a minute), then opens the app.
        p.arguments = ["-c", "i=0; while kill -0 \"$1\" 2>/dev/null && [ $i -lt 300 ]; do sleep 0.2; i=$((i+1)); done; /usr/bin/open \"$2\"",
                       "relaunch", String(getpid()), app.path]
        guard (try? p.run()) != nil else { return false }
        NSApp.terminate(nil)
        return true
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
