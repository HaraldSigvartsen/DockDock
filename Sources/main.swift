import AppKit
import Carbon
import Combine
import SwiftUI
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static var shared: AppDelegate!
    /// One controller (panel + frame loop) per enabled dock.
    private(set) var controllers: [UUID: DockController] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    override init() {
        super.init()
        AppDelegate.shared = self
    }

    /// Snapshot and self-test runs: no single-instance check and no macOS Dock changes.
    static var isToolRun: Bool {
        CommandLine.arguments.contains { $0.hasPrefix("--snapshot") || $0 == "--updater-dry-run" || $0 == "--updater-notify-test"
            || $0 == "--fullscreen-report" || $0 == "--menu-probe" } || SelfTest.isRequested || IdleReport.isRequested
    }

    /// Controllers in the order the docks are listed in settings.
    var orderedControllers: [DockController] {
        Store.shared.config.docks.compactMap { controllers[$0.id] }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // `DockDock --fullscreen-report`: what the full-screen detection sees, as text (no docks, nothing changes).
        if CommandLine.arguments.contains("--fullscreen-report") {
            print(FullScreenWatch.report())
            fflush(stdout)
            exit(0)
        }
        if CommandLine.arguments.contains("--updater-notify-test") { Updater.notifyTest(); return }
        if let i = CommandLine.arguments.firstIndex(of: "--updater-dry-run"), i + 1 < CommandLine.arguments.count {
            Updater.dryRun(into: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            return
        }
        // Only one instance: a second copy (another folder, `open -n`) hands over to the running one and quits, without
        // having touched the config or the macOS Dock.
        if !AppDelegate.isToolRun, let running = AppDelegate.otherInstance() {
            AppDelegate.handOver(to: running)
            return
        }
        NSApp.setActivationPolicy(.accessory)
        if !AppDelegate.isToolRun {
            installSignalHandlers()
            Store.shared.saveFailureHandler = { problem in DispatchQueue.main.async { AppDelegate.tellAboutSaveFailure(problem) } }
        }
        _ = SystemMonitor.shared
        syncDocks()
        // Rebuild the set of dock panels when docks are added, removed, turned on or off.
        Store.shared.$config
            .map { $0.docks.filter(\.enabled).map(\.id) }
            .removeDuplicates()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.syncDocks() } }
            .store(in: &cancellables)
        BadgeMonitor.shared.onNewBadge = { [weak self] paths in
            self?.orderedControllers.forEach { $0.notify(paths) }
        }
        if SelfTest.isRequested { SelfTest.run(self); return }
        if ReadmeArt.isRequested { ReadmeArt.run(self); return }
        if MenuProbe.isRequested { MenuProbe.run(self); return }
        if IdleReport.isRequested { IdleReport.run(self); return }
        // Never in snapshot runs either: tests must not move real windows.
        if !AppDelegate.isToolRun { WindowClearance.shared.start() }
        updateStatusItem()
        registerHotkeys()
        Updater.shared.start()
        Updater.shared.$status
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshUpdateBadge() }
            .store(in: &cancellables)
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot-settings"), i + 2 < args.count {
            let dockIdx = i + 3 < args.count ? Int(args[i + 3]) : nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                MainActor.assumeIsolated { self.snapshotSettings(to: args[i + 1], page: args[i + 2], dockIndex: dockIdx) }
            }
            return
        }
        if let i = args.firstIndex(of: "--snapshot-gallery"), i + 1 < args.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                MainActor.assumeIsolated { self.snapshotGallery(to: args[i + 1]) }
            }
            return
        }
        if let i = args.firstIndex(of: "--snapshot-widgets"), i + 2 < args.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                MainActor.assumeIsolated { self.snapshotWidgets(to: args[i + 1], kinds: args[i + 2]) }
            }
            return
        }
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let hoverFrac = i + 2 < args.count ? Double(args[i + 2]) : nil
            let dockIdx = i + 3 < args.count ? Int(args[i + 3]) : nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                MainActor.assumeIsolated { self.snapshot(to: args[i + 1], hoverFrac: hoverFrac, dockIndex: dockIdx) }
            }
            return
        }
        if Store.shared.settings.replaceSystemDock {
            SystemDock.hide()
        } else {
            // A run that died with the macOS Dock hidden (crash, kill, lost settings) must not leave no dock at all.
            SystemDock.reconcileAtLaunch()
        }
        // First launch after install: the "Get set up" card on General, in a normal window, instead of a system prompt.
        if FirstRun.consume() { DispatchQueue.main.async { self.openSettings(page: .general) } }
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard !AppDelegate.isToolRun, !controllers.isEmpty else { return }
        if Store.shared.settings.replaceSystemDock { SystemDock.restore() }
        Store.shared.save()
    }

    // MARK: One instance, signals, save problems

    /// Another running copy of this app (same bundle id), if there is one.
    static func otherInstance() -> NSRunningApplication? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first { $0.processIdentifier != me && !$0.isTerminated }
    }

    /// Opens the running copy again (it answers by opening Settings, like launching an app that's already open), then quits.
    static func handOver(to running: NSRunningApplication) {
        var done = false
        func finish() { if !done { done = true; NSApp.terminate(nil) } }
        if let url = running.bundleURL {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in DispatchQueue.main.async { finish() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { finish() }   // never linger if the answer doesn't come
        } else {
            running.activate()
            finish()
        }
    }

    private var signalSources: [DispatchSourceSignal] = []
    private var signalled = false

    /// `kill`, a closing terminal and Ctrl-C quit the normal way, so the macOS Dock comes back and the config is saved.
    /// (A second signal while that is stuck quits at once, after putting the Dock back.)
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGHUP, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { [weak self] in
                guard let self else { return }
                if self.signalled {
                    if Store.shared.settings.replaceSystemDock { SystemDock.restore() }
                    Store.shared.save()
                    exit(0)
                }
                self.signalled = true
                NSApp.terminate(nil)
            }
            src.resume()
            signalSources.append(src)
        }
    }

    private static var toldAboutSaveFailure = false
    /// The config can't be written (disk full, folder not writable): once per launch, say so, because everything the
    /// person changes from here would be lost when DockDock quits.
    static func tellAboutSaveFailure(_ problem: String) {
        guard !toldAboutSaveFailure else { return }
        toldAboutSaveFailure = true
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = "DockDock can’t save your settings"
        a.informativeText = problem + " Changes you make now will be lost when DockDock quits. DockDock keeps trying; free up some space or fix the folder and it saves by itself."
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    /// dockdock:// links (URLCommands.swift).
    func application(_ application: NSApplication, open urls: [URL]) {
        DockURLHandler.handle(urls)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    // MARK: Docks

    func syncDocks() {
        let wanted = Store.shared.config.docks.filter(\.enabled).map(\.id)
        for (id, c) in controllers where !wanted.contains(id) {
            c.teardown()
            controllers[id] = nil
        }
        for id in wanted where controllers[id] == nil {
            controllers[id] = DockController(dockID: id)
        }
    }

    /// The dock (other than `except`) that is showing under the cursor.
    func dock(under p: NSPoint, except: UUID? = nil) -> DockController? {
        orderedControllers.first { $0.dockID != except && $0.containsMouse(p) }
    }

    /// Profile hotkeys act on the dock under the cursor, otherwise on the first dock that may switch profile.
    func profileTarget() -> UUID? {
        if let c = dock(under: NSEvent.mouseLocation), c.dock.allowProfileSwitch { return c.dockID }
        return orderedControllers.first { $0.dock.allowProfileSwitch }?.dockID
    }

    func toggleAllDocks() { orderedControllers.forEach { $0.toggleVisibility() } }

    @MainActor private func snapshot(to path: String, hoverFrac: Double?, dockIndex: Int?) {
        let list = orderedControllers
        guard let c = dockIndex.flatMap({ $0 < list.count ? list[$0] : nil }) ?? list.first else { NSApp.terminate(nil); return }
        SnapshotFixture.applyDock()
        OffscreenRender.active = true   // no AppKit placeholders over the tiles
        c.relayout()
        let st = c.state
        st.visible = true
        if CommandLine.arguments.contains("--jiggle") { JiggleMode.shared.beginWithoutMonitors() }
        if let f = hoverFrac {
            let g = st.geo
            st.hovering = true
            st.mag = MagState(x: g.baseStart + g.baseLength * f, amount: 1, inBand: true)
        }
        let view = DockRootView(state: st).background(Color(white: 0.55))
        let r = ImageRenderer(content: view)
        r.scale = 2
        if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
        NSApp.terminate(nil)
    }

    /// `--snapshot-widgets out.png kind1,kind2,…` draws just those widgets (live in dark, gallery preview in light),
    /// and each one's popover next to it as out-<kind>.png – without the dock's menus, which render as placeholders.
    @MainActor private func snapshotWidgets(to path: String, kinds: String) {
        let theme = Store.shared.config.docks.first?.theme ?? Theme()
        let list = kinds.split(separator: ",").compactMap { WidgetKind(rawValue: String($0)) }
        func write(_ view: some View, _ file: String) {
            let r = ImageRenderer(content: view)
            r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: file))
            }
        }
        // `--sizes 24,50,128` draws one dark and one light row per icon size (default 56).
        let args = CommandLine.arguments
        let sizes = args.firstIndex(of: "--sizes").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
            .map { $0.split(separator: ",").compactMap { Double($0) }.map { CGFloat($0) } }.flatMap { $0.isEmpty ? nil : $0 } ?? [56]
        func row(_ live: Bool, _ size: CGFloat) -> some View {
            HStack(spacing: 8) {
                ForEach(list) { k in WidgetContent(item: .widget(k), size: size, theme: theme, interactive: live) }
            }
            .padding(10)
        }
        write(VStack(alignment: .leading, spacing: 12) {
            ForEach(sizes, id: \.self) { size in
                row(true, size).background(RoundedRectangle(cornerRadius: 18).fill(Color(white: 0.13))).environment(\.colorScheme, .dark)
                row(false, size).background(RoundedRectangle(cornerRadius: 18).fill(Color(white: 0.93))).environment(\.colorScheme, .light)
            }
        }.padding(16).background(Color(white: 0.5)), path)
        for k in list where k.spec?.hasPopover == true {
            var item = DockItem.widget(k)
            item.config = nil
            let ctx = WidgetContext(item: item, size: 56, tiles: true, accent: theme.accent.color, interactive: k != .snippets,
                                    openPopover: {}, closePopover: {})
            if k == .qrCode { EWQRModel.shared.text[item.id] = "https://example.com" }
            if k == .calculator {
                EWCalcModel.shared.input[item.id] = "12*7"; EWCalcModel.shared.commit(item.id)
                EWCalcModel.shared.input[item.id] = "200+15%"
            }
            write(WidgetRegistry.popover(k.rawValue, ctx: ctx).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
                  path.replacingOccurrences(of: ".png", with: "-\(k.rawValue).png"))
        }
        NSApp.terminate(nil)
    }

    @MainActor private func snapshotSettings(to path: String, page: String, dockIndex: Int?) {
        SettingsNav.shared.page = SettingsPage.named(page) ?? .docks
        let args = CommandLine.arguments
        SnapshotFixture.apply(args)
        if let j = args.firstIndex(of: "--category"), j + 1 < args.count { DEModel.shared.category = args[j + 1] }
        let docks = Store.shared.config.docks
        if let i = dockIndex, i < docks.count { SettingsNav.shared.selectedDock = docks[i].id }
        NSApp.appearance = NSAppearance(named: args.contains("--dark") ? .darkAqua : .aqua)
        if page == "themeeditor" {
            let w = PreviewWallpaper(rawValue: args.last(where: { PreviewWallpaper(rawValue: $0) != nil }) ?? "") ?? .colorful
            ThemeEditorView.writeSnapshot(to: path, wallpaper: w)
            NSApp.terminate(nil)
            return
        }
        let size = args.firstIndex(of: "--size").map { args[$0 + 1].split(separator: "x").compactMap { Double($0) } } ?? []
        WindowShot.capture(SettingsView(height: size.count == 2 ? size[1] : 640).appLocaleEnvironment(),
                           size: CGSize(width: 900, height: size.count == 2 ? size[1] : 640), dark: args.contains("--dark"), to: path)
        NSApp.terminate(nil)
    }

    // MARK: Hotkeys

    func registerHotkeys() {
        let hk = HotKeys.shared
        hk.unregisterAll()
        guard Store.shared.settings.hotkeysEnabled else { KeyboardAccess.shared.end(restoreFocus: false); return }
        hk.register(id: 1, keyCode: kVK_ANSI_D, modifiers: HotKeys.mods) { [weak self] in self?.toggleAllDocks() }
        hk.register(id: 2, keyCode: kVK_ANSI_E, modifiers: HotKeys.mods) { JiggleMode.shared.toggle() }
        if Store.shared.settings.keyboardAccess {
            let s = Store.shared.settings.keyboardShortcut
            hk.register(id: 3, keyCode: s.keyCode, modifiers: s.modifiers) { KeyboardAccess.shared.toggle() }
        } else {
            KeyboardAccess.shared.end(restoreFocus: false)
        }
        for (i, key) in HotKeys.numberKeys.enumerated() {
            hk.register(id: UInt32(10 + i), keyCode: key, modifiers: HotKeys.mods) { [weak self] in
                guard let target = self?.profileTarget() else { return }
                withAnimation(.spring(duration: 0.3)) { Store.shared.switchProfile(dock: target, number: i) }
            }
        }
    }

    // MARK: Status item

    private var updateDot: NSView?

    func updateStatusItem() {
        if Store.shared.settings.showMenuBarIcon {
            if statusItem == nil { setupStatusItem() }
        } else if let s = statusItem {
            NSStatusBar.system.removeStatusItem(s)
            statusItem = nil
        }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem?.button?.image = Self.menuBarImage()
        let menu = NSMenu()
        menu.delegate = self
        statusItem?.menu = menu
        refreshUpdateBadge()
    }

    /// The app icon's idea as a template image: a short bar stacked above a wide one, with the front bar's tiles
    /// cut out. Drawn at 18 pt so it stays sharp at any scale; the system tints it for light/dark menu bars.
    private static func menuBarImage() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 4, y: 10.5, width: 10, height: 4.5), xRadius: 2, yRadius: 2).fill()
            NSBezierPath(roundedRect: NSRect(x: 1, y: 3, width: 16, height: 6.5), xRadius: 2.5, yRadius: 2.5).fill()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            for i in 0..<3 {   // three tiles (four don't stay legible at 18 pt), 2.6 pt, 1.2 pt apart, centred in the front bar
                NSBezierPath(roundedRect: NSRect(x: 3.9 + CGFloat(i) * 3.8, y: 4.95, width: 2.6, height: 2.6), xRadius: 0.7, yRadius: 0.7).fill()
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "DockDock"
        return img
    }

    /// The release waiting to be installed, if an update check has found one.
    private var pendingUpdate: Updater.Release? {
        MainActor.assumeIsolated { if case .available(let r) = Updater.shared.status { return r } else { return nil } }
    }

    /// An update is ready: the menu bar icon gets a red dot, like an app's badge.
    func refreshUpdateBadge() {
        guard let button = statusItem?.button else { return }
        if pendingUpdate == nil { updateDot?.removeFromSuperview(); updateDot = nil; return }
        // The dot takes the accent colour of the first dock's theme, so it belongs to the look you picked.
        let accent = Store.shared.config.docks.first?.theme.accent ?? Theme().accent
        let dotColor = NSColor(srgbRed: accent.r, green: accent.g, blue: accent.b, alpha: 1)
        if updateDot == nil {
            let dot = NSView(frame: NSRect(x: 0, y: 0, width: 8, height: 8))
            dot.wantsLayer = true
            dot.layer?.cornerRadius = 4
            dot.layer?.borderWidth = 1
            dot.layer?.borderColor = NSColor.white.withAlphaComponent(0.9).cgColor
            button.addSubview(dot)
            updateDot = dot
        }
        updateDot?.layer?.backgroundColor = dotColor.cgColor
        let b = button.bounds
        updateDot?.frame = NSRect(x: b.maxX - 12, y: button.isFlipped ? 2 : b.height - 10, width: 8, height: 8)
        button.toolTip = "A DockDock update is ready"
    }

    @objc func installUpdateAction() {
        if let r = pendingUpdate { MainActor.assumeIsolated { Updater.shared.offer(r) } }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let store = Store.shared
        let docks = store.config.docks

        if let r = pendingUpdate {
            let update = NSMenuItem(title: "Update to DockDock \(r.version)…", action: #selector(installUpdateAction), keyEquivalent: "")
            update.target = self
            menu.addItem(update)
            menu.addItem(.separator())
        }
        let toggle = NSMenuItem(title: docks.count > 1 ? "Show / Hide Docks" : "Show / Hide Dock",
                                action: #selector(toggleDock), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        let editing = JiggleMode.shared.active
        let jiggle = NSMenuItem(title: editing ? "Done Editing Docks" : (docks.count > 1 ? "Edit Docks on Screen" : "Edit Dock on Screen"),
                                action: #selector(toggleJiggle), keyEquivalent: "e")
        jiggle.keyEquivalentModifierMask = [.control, .option, .command]
        jiggle.target = self
        menu.addItem(jiggle)
        menu.addItem(.separator())

        func profileItems(for dock: DockConfig, into m: NSMenu) {
            let current = store.profile(forDock: dock.id).id
            for (i, p) in store.config.profiles.enumerated() {
                let item = NSMenuItem(title: p.name, action: #selector(switchProfile(_:)), keyEquivalent: "")
                item.tag = i
                item.representedObject = dock.id
                item.target = self
                item.state = p.id == current ? .on : .off
                m.addItem(item)
            }
        }

        if docks.count == 1, let d = docks.first {
            addContentItems(for: d, into: menu)
            menu.addItem(.separator())
            let header = NSMenuItem(title: "Profiles", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            profileItems(for: d, into: menu)
        } else {
            let header = NSMenuItem(title: "Docks", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for d in docks {
                let item = NSMenuItem(title: d.name, action: nil, keyEquivalent: "")
                let sub = NSMenu()
                let shown = NSMenuItem(title: "Show This Dock", action: #selector(toggleDockEnabled(_:)), keyEquivalent: "")
                shown.representedObject = d.id
                shown.target = self
                shown.state = d.enabled ? .on : .off
                sub.addItem(shown)
                sub.addItem(.separator())
                addContentItems(for: d, into: sub)
                sub.addItem(.separator())
                profileItems(for: d, into: sub)
                item.submenu = sub
                if !d.enabled { item.title += " (off)" }
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())

        let replace = NSMenuItem(title: "Replace the macOS Dock", action: #selector(toggleReplace), keyEquivalent: "")
        replace.target = self
        replace.state = store.settings.replaceSystemDock ? .on : .off
        menu.addItem(replace)

        let diag = NSMenuItem(title: "Full-Screen Diagnostics", action: nil, keyEquivalent: "")
        let diagMenu = NSMenu()
        let copyNow = NSMenuItem(title: "Copy Report", action: #selector(copyFullScreenReport), keyEquivalent: "")
        copyNow.target = self
        let copyLater = NSMenuItem(title: "Copy Report in 10 Seconds (go to the full-screen app first)", action: #selector(copyFullScreenReportLater), keyEquivalent: "")
        copyLater.target = self
        diagMenu.addItem(copyNow)
        diagMenu.addItem(copyLater)
        diag.submenu = diagMenu
        menu.addItem(diag)

        let copyDiag = NSMenuItem(title: "Copy Diagnostics", action: #selector(copyDiagnosticsAction), keyEquivalent: "")
        copyDiag.target = self
        menu.addItem(copyDiag)

        let backUp = NSMenuItem(title: "Back Up Settings…", action: #selector(backUpSettingsAction), keyEquivalent: "")
        backUp.target = self
        menu.addItem(backUp)
        let restore = NSMenuItem(title: "Restore Settings…", action: #selector(restoreSettingsAction), keyEquivalent: "")
        restore.target = self
        menu.addItem(restore)

        let update = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdatesAction), keyEquivalent: "")
        update.target = self
        menu.addItem(update)
        // Hold ⌥: a plain-text report for when a window ends up under the dock (see WindowClearance.swift).
        let report = NSMenuItem(title: "Copy Window Clearance Report", action: #selector(copyClearanceReportAction), keyEquivalent: "")
        report.target = self
        report.isAlternate = true
        report.keyEquivalentModifierMask = .option
        menu.addItem(report)
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit DockDock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    /// "Add Widget ▸", widget gallery, "Add App or Folder…" and "Theme ▸" for one dock.
    private func addContentItems(for dock: DockConfig, into menu: NSMenu) {
        let store = Store.shared
        let widgets = NSMenuItem(title: "Add Widget", action: nil, keyEquivalent: "")
        let wm = NSMenu()
        let gallery = NSMenuItem(title: "Open Widget Gallery…", action: #selector(showGalleryAction(_:)), keyEquivalent: "")
        gallery.target = self
        gallery.representedObject = MenuPayload(dock: dock.id)
        wm.addItem(gallery)
        for cat in WidgetKind.categories {
            wm.addItem(.separator())
            let header = NSMenuItem(title: cat, action: nil, keyEquivalent: "")
            header.isEnabled = false
            wm.addItem(header)
            for w in WidgetKind.allCases where w.category == cat {
                let it = NSMenuItem(title: w.title, action: #selector(addWidgetAction(_:)), keyEquivalent: "")
                it.image = NSImage(systemSymbolName: w.symbol, accessibilityDescription: nil)
                it.target = self
                it.representedObject = MenuPayload(dock: dock.id, widget: w)
                wm.addItem(it)
            }
        }
        widgets.submenu = wm
        menu.addItem(widgets)

        let addApp = NSMenuItem(title: "Add App or Folder…", action: #selector(addAppAction(_:)), keyEquivalent: "")
        addApp.target = self
        addApp.representedObject = MenuPayload(dock: dock.id)
        menu.addItem(addApp)

        let themes = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
        let tm = NSMenu()
        for t in Theme.presets + store.settings.customThemes {
            let it = NSMenuItem(title: t.name, action: #selector(setThemeAction(_:)), keyEquivalent: "")
            it.target = self
            it.state = dock.theme.id == t.id ? .on : .off
            it.representedObject = MenuPayload(dock: dock.id, theme: t)
            tm.addItem(it)
        }
        themes.submenu = tm
        menu.addItem(themes)
    }

    @objc private func addWidgetAction(_ sender: NSMenuItem) {
        guard let p = sender.representedObject as? MenuPayload, let w = p.widget else { return }
        withAnimation(.spring(duration: 0.3)) { Store.shared.add(.widget(w), toDock: p.dock) }
    }
    @objc private func addAppAction(_ sender: NSMenuItem) {
        guard let p = sender.representedObject as? MenuPayload else { return }
        pickAndAdd(dock: p.dock)
    }
    @objc private func setThemeAction(_ sender: NSMenuItem) {
        guard let p = sender.representedObject as? MenuPayload, let t = p.theme else { return }
        Store.shared.updateDock(p.dock) { $0.theme = t }
    }
    @objc private func showGalleryAction(_ sender: NSMenuItem) {
        guard let p = sender.representedObject as? MenuPayload else { return }
        // After the menu has closed, so its click doesn't count as a click elsewhere.
        DispatchQueue.main.async { self.showGallery(dock: p.dock) }
    }

    /// The widget gallery window, adding to `dock`.
    func showGallery(dock: UUID) { WidgetGalleryWindow.shared.show(dock: dock) }

    @objc private func toggleDock() { toggleAllDocks() }
    @objc private func toggleJiggle() {
        // After the menu has closed, so its click doesn't count as a click elsewhere.
        DispatchQueue.main.async { JiggleMode.shared.toggle() }
    }
    @objc private func switchProfile(_ sender: NSMenuItem) {
        Store.shared.switchProfile(dock: sender.representedObject as? UUID, number: sender.tag)
    }
    @objc private func toggleDockEnabled(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        let store = Store.shared
        let on = store.dock(id).enabled
        if on && store.enabledDockCount <= 1 { return }
        store.updateDock(id) { $0.enabled = !on }
    }
    @objc func copyClearanceReportAction() { WindowClearance.shared.copyReport() }
    @MainActor @objc private func copyDiagnosticsAction() { AppDiagnostics.copy() }
    @objc func checkForUpdatesAction() { Task { await Updater.shared.check(userInitiated: true) } }

    @objc private func openSettingsAction() { openSettings() }
    @MainActor @objc private func copyFullScreenReport() { FullScreenWatch.copyReport() }

    @MainActor @objc private func copyFullScreenReportLater() { FullScreenWatch.copyReport(after: 10) }

    @objc private func toggleReplace() {
        let on = !Store.shared.settings.replaceSystemDock
        Store.shared.config.settings.replaceSystemDock = on
        on ? SystemDock.hide() : SystemDock.restore()
    }

    // MARK: Windows

    /// Opens settings, optionally with a dock selected and a page shown.
    func openSettings(dock: UUID? = nil, page: SettingsPage? = nil) {
        if let dock { SettingsNav.shared.selectedDock = dock }
        if let page { SettingsNav.shared.page = page }
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "DockDock"
            // Fixed width (the pages are laid out for it), but taller is allowed: more of a page shows without scrolling.
            w.contentMinSize = NSSize(width: 900, height: 520)
            w.contentMaxSize = NSSize(width: 900, height: 4000)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            let host = NSHostingController(rootView: SettingsView().appLocaleEnvironment())
            host.sizingOptions = []   // the window's own size rules, not the content's ideal size
            w.contentViewController = host
            w.setContentSize(NSSize(width: 900, height: 640))
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func pickAndAdd(dock: UUID?) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.application, .folder]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add to Dock"
        if panel.runModal() == .OK {
            withAnimation { Store.shared.addPaths(panel.urls, toDock: dock) }
        }
    }
}

/// Carries the target dock (and widget/theme) through an NSMenuItem.
final class MenuPayload: NSObject {
    let dock: UUID
    let widget: WidgetKind?
    let theme: Theme?
    init(dock: UUID, widget: WidgetKind? = nil, theme: Theme? = nil) {
        self.dock = dock
        self.widget = widget
        self.theme = theme
    }
}

// MARK: - Entry point

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
