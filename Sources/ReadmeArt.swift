import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Offscreen rendering

/// True while DockDock draws its own views into images (`--snapshot-readme`). ImageRenderer can't draw
/// AppKit-backed pieces (context menus, blur, hover anchors) and paints placeholders for them, so the
/// dock leaves those out or approximates them while this is on.
enum OffscreenRender {
    static var active = false
}

extension View {
    /// `.contextMenu`, left out while rendering offscreen.
    @ViewBuilder func liveContextMenu<M: View>(@ViewBuilder _ menu: () -> M) -> some View {
        if OffscreenRender.active { self } else { contextMenu(menuItems: menu) }
    }

    /// `.windowPreview`, left out while rendering offscreen.
    @ViewBuilder func liveWindowPreview(app: NSRunningApplication?, hovered: Bool, edge: String, enabled: Bool,
                                       delay: Double) -> some View {
        if OffscreenRender.active { self } else { windowPreview(app: app, hovered: hovered, edge: edge, enabled: enabled, delay: delay) }
    }

    /// `.popover`, left out while rendering offscreen.
    @ViewBuilder func livePopover<C: View>(isPresented: Binding<Bool>, arrowEdge: Edge,
                                           @ViewBuilder content: @escaping () -> C) -> some View {
        if OffscreenRender.active { self } else { popover(isPresented: isPresented, arrowEdge: arrowEdge, content: content) }
    }

    /// `.onDrag`, left out while rendering offscreen.
    @ViewBuilder func liveOnDrag(_ data: @escaping () -> NSItemProvider) -> some View {
        if OffscreenRender.active { self } else { onDrag(data) }
    }

    /// `.onDrop`, left out while rendering offscreen.
    @ViewBuilder func liveOnDrop(of types: [UTType], delegate: some DropDelegate) -> some View {
        if OffscreenRender.active { self } else { onDrop(of: types, delegate: delegate) }
    }
}

// MARK: - README images

/// `DOCKDOCK_SUPPORT_DIR=<throwaway> DockDock --snapshot-readme <folder>` renders the README images
/// (hero desktop, themes, widgets) from a demo setup with Apple's own apps. It replaces the config in the
/// throwaway folder, so it refuses to run without one, and never touches the macOS Dock.
enum ReadmeArt {
    static var isRequested: Bool { CommandLine.arguments.contains("--snapshot-readme") }

    @MainActor static func run(_ app: AppDelegate) {
        let env = ProcessInfo.processInfo.environment
        guard [env["DOCKDOCK_SUPPORT_DIR"], env["HAVN_SUPPORT_DIR"]].contains(where: { !($0 ?? "").isEmpty }) else {
            print("snapshot-readme: set DOCKDOCK_SUPPORT_DIR to a throwaway folder (the demo replaces its config)")
            exit(2)
        }
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot-readme"), i + 1 < args.count else {
            print("usage: DockDock --snapshot-readme <output folder>")
            exit(2)
        }
        let out = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        OffscreenRender.active = true
        NowPlayingModel.shared.showSample(title: "Northern Lights", artist: "Aurora Fields")
        let demo = Demo()
        Store.shared.config = demo.config(base: Store.shared.config)
        var steps: [() -> Void] = []
        func next() {
            guard !steps.isEmpty else { print("snapshot-readme: wrote \(out.path)"); exit(0) }
            steps.removeFirst()()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { MainActor.assumeIsolated { next() } }
        }
        // Hero: the three docks on a desktop, the main dock magnified over Music.
        steps.append { MainActor.assumeIsolated { hero(app, demo, out) } }
        // Themes: the main dock in several themes, stacked.
        var themeShots: [(String, NSImage)] = []
        for id in ["liquid", "midnight", "neon", "fjord", "sunset", "paper"] {
            steps.append {
                Store.shared.updateDock(demo.mainDock) { $0.theme = Demo.theme(id); $0.profileID = demo.themes.id }
            }
            steps.append {
                MainActor.assumeIsolated {
                    guard let c = app.controllers[demo.mainDock], let img = dockImage(c, hover: nil) else { return }
                    themeShots.append((Demo.theme(id).name, trimmed(img)))
                }
            }
        }
        steps.append { MainActor.assumeIsolated { themes(themeShots, out) } }
        // Widgets: two widget docks, stacked.
        var widgetShots: [NSImage] = []
        for profile in [demo.widgetsA, demo.widgetsB, demo.widgetsC] {
            steps.append {
                Store.shared.updateDock(demo.mainDock) { $0.theme = Demo.theme("midnight"); $0.profileID = profile.id }
            }
            steps.append {
                MainActor.assumeIsolated {
                    guard let c = app.controllers[demo.mainDock], let img = dockImage(c, hover: nil) else { return }
                    widgetShots.append(trimmed(img))
                }
            }
        }
        steps.append { MainActor.assumeIsolated { widgets(widgetShots, out) } }
        // Window previews: the dock with a preview panel above Safari. A headless run has no Screen Recording, so
        // the cards show the app icon, as they do for anyone who hasn't allowed it (the hint row is left out:
        // ImageRenderer paints its button as a black box).
        steps.append {
            Store.shared.updateDock(demo.mainDock) {
                $0.theme = Demo.theme("liquid"); $0.profileID = demo.themes.id; $0.showLabels = false
            }
        }
        steps.append { MainActor.assumeIsolated { previews(app, demo, out) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { MainActor.assumeIsolated { next() } }
    }

    // MARK: Demo setup

    struct Demo {
        let mainDock = UUID(), sideDock = UUID(), floatDock = UUID()
        let main: Profile, side: Profile, studio: Profile, themes: Profile, widgetsA: Profile, widgetsB: Profile, widgetsC: Profile

        static func theme(_ id: String) -> Theme { Theme.presets.first { $0.id == "preset." + id } ?? Theme.presets[0] }

        init() {
            func apps(_ paths: [String]) -> [DockItem] {
                // Resolve links (Safari lives in a cryptex) so icons don't get an alias arrow.
                paths.filter { FileManager.default.fileExists(atPath: $0) }
                    .map { DockItem.app(URL(fileURLWithPath: $0).resolvingSymlinksInPath().path) }
            }
            let sys = "/System/Applications/"
            let core = apps(["/System/Library/CoreServices/Finder.app", "/Applications/Safari.app", sys + "Messages.app",
                             sys + "Mail.app", sys + "Maps.app", sys + "Photos.app", sys + "Music.app",
                             sys + "Calendar.app", sys + "Notes.app"])
            main = Profile(name: "Main", items: core + [.separator, .widget(.clock), .widget(.nowPlaying), .separator]
                           + apps([sys + "System Settings.app"]) + [.widget(.trash)])
            side = Profile(name: "Glance", items: [.widget(.date), .widget(.analogClock), .widget(.battery), .widget(.pomodoro)])
            studio = Profile(name: "Studio", items: apps([sys + "Utilities/Terminal.app", sys + "Freeform.app",
                                                          sys + "Podcasts.app", sys + "App Store.app", sys + "Preview.app"]))
            themes = Profile(name: "Themes", items: Array(core.prefix(8)) + [.widget(.trash)])
            func w(_ kinds: [WidgetKind]) -> [DockItem] { kinds.map { DockItem.widget($0) } }
            widgetsA = Profile(name: "Time", items: w([.clock, .analogClock, .flipClock, .date, .monthCalendar, .timeZones, .sunTimes]))
            widgetsB = Profile(name: "Mac", items: w([.nowPlaying, .battery, .stats, .disk, .uptime, .volume, .darkMode]))
            widgetsC = Profile(name: "Focus", items: w([.pomodoro, .timer, .stopwatch, .water, .todo, .calculator, .progress]))
        }

        func config(base: Config) -> Config {
            var c = base
            c.profiles = [main, side, studio, themes, widgetsA, widgetsB, widgetsC]
            c.settings.replaceSystemDock = false
            c.settings.showBadges = false
            c.settings.showProfileSwitcher = false
            func dock(_ id: UUID, _ name: String, _ profile: Profile, _ edge: DockEdge, _ theme: String,
                      _ size: Double, _ f: (inout DockConfig) -> Void = { _ in }) -> DockConfig {
                var d = DockConfig()
                d.id = id; d.name = name; d.profileID = profile.id; d.edge = edge; d.theme = Demo.theme(theme)
                d.iconSize = size; d.magnifiedSize = size * 1.75; d.visibility = .always
                d.showRunning = false; d.showAddButton = false; d.showLabels = true
                f(&d)
                return d
            }
            c.docks = [
                dock(mainDock, "Main", main, .bottom, "liquid", 58) { $0.distance = 10 },
                dock(sideDock, "Glance", side, .right, "midnight", 54) { $0.distance = 14 },
                dock(floatDock, "Studio", studio, .floating, "sunset", 46) {
                    $0.floatPositions = ["default": FloatPos(x: 0.2, y: 0.8)]
                    if let s = NSScreen.main, let key = Displays.uuid(s) { $0.floatPositions[key] = FloatPos(x: 0.2, y: 0.8) }
                },
            ]
            return c
        }
    }

    // MARK: Scenes

    @MainActor private static func hero(_ app: AppDelegate, _ demo: Demo, _ out: URL) {
        guard let screen = NSScreen.main else { return }
        let frame = screen.frame
        let menuBar = max(24, frame.maxY - screen.visibleFrame.maxY)
        var layers: [(DockState, CGRect)] = []
        for id in [demo.sideDock, demo.floatDock, demo.mainDock] {
            guard let c = app.controllers[id] else { continue }
            c.relayout()
            let st = c.state
            st.visible = true
            st.hovering = false
            st.mag = MagState()
            if id == demo.mainDock, let k = st.entries.firstIndex(where: { $0.pinnedItem?.path?.hasSuffix("/Music.app") == true }) {
                st.hovering = true
                st.mag = MagState(x: center(of: k, st), amount: 1, inBand: true)
            }
            layers.append((st, c.panel.frame))
        }
        let view = ZStack(alignment: .topLeading) {
            ReadmeWallpaper(dockGlow: CGPoint(x: 0.5, y: 0.96), dockGlowWidth: 0.62)
            ReadmeMenuBar(height: menuBar)
            // Title card in the middle of the desktop.
            VStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high)
                    .frame(width: 168, height: 168)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                Text("DockDock").font(.system(size: 72, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                Text("Your Dock, but yours.")
                    .font(.system(size: 24, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.78))
            }
            .frame(width: frame.width, height: frame.height * 0.78)
            ForEach(Array(layers.enumerated()), id: \.offset) { _, layer in
                DockRootView(state: layer.0)
                    .frame(width: layer.1.width, height: layer.1.height)
                    .offset(x: layer.1.minX - frame.minX, y: frame.maxY - layer.1.maxY)
            }
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
        .clipped()
        write(view, to: out.appendingPathComponent("hero.jpg"), width: 1600)
    }

    /// The dock with the window preview panel above Safari. Built from the real preview views.
    @MainActor private static func previews(_ app: AppDelegate, _ demo: Demo, _ out: URL) {
        guard let c = app.controllers[demo.mainDock] else { return }
        c.relayout()
        let st = c.state
        st.visible = true
        st.hovering = false
        st.mag = MagState()
        if let k = st.entries.firstIndex(where: { $0.pinnedItem?.path?.hasSuffix("/Safari.app") == true }) {
            st.hovering = true
            st.mag = MagState(x: center(of: k, st), amount: 1, inBand: true)
        }
        let icon = st.entries.firstIndex(where: { $0.pinnedItem?.path?.hasSuffix("/Safari.app") == true }).map { center(of: $0, st) } ?? 0

        let model = WPModel()
        model.appName = "Safari"
        // A plain bitmap: an icon from NSWorkspace draws lazily, and ImageRenderer then paints a black box.
        let raw = NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: "/Applications/Safari.app").resolvingSymlinksInPath().path)
        var rect = NSRect(x: 0, y: 0, width: 128, height: 128)
        model.appIcon = raw.cgImage(forProposedRect: &rect, context: nil, hints: nil)
            .map { NSImage(cgImage: $0, size: NSSize(width: 64, height: 64)) } ?? raw
        let titles = ["Apple", "Swift.org", "Wikipedia"]
        model.windows = titles.enumerated().map { i, t in
            WPWindow(id: "w\(i)", windowID: 0, title: t, minimized: i == 2, frame: CGRect(x: 0, y: 0, width: 1280, height: 800), ax: nil)
        }
        model.canCapture = false
        model.canClose = true
        model.hoveredID = "w1"
        model.appeared = true
        model.metrics = WPMetrics.fitting(count: 3, vertical: false, footer: false, available: 900)
        let panelSize = model.metrics.windowSize

        let size = c.panel.frame.size
        let W = max(size.width - 200, panelSize.width + 80), H = size.height + panelSize.height - 40
        let dockX = (W - size.width) / 2, dockY = H - size.height - 12
        let view = ZStack(alignment: .topLeading) {
            ReadmeWallpaper(dockGlow: CGPoint(x: 0.5, y: (dockY + size.height - 30) / H), dockGlowWidth: size.width / W * 1.05)
            DockRootView(state: st).frame(width: size.width, height: size.height).offset(x: dockX, y: dockY)
            WPPanelView(model: model, interactive: false)
                .offset(x: min(max(dockX + icon - panelSize.width / 2, 12), W - panelSize.width - 12), y: dockY - panelSize.height + 96)
        }
        .frame(width: W, height: H, alignment: .topLeading).clipped()
        write(view, to: out.appendingPathComponent("previews.jpg"), width: 1600)
    }

    @MainActor private static func themes(_ shots: [(String, NSImage)], _ out: URL) {
        // Every dock gets the same box (shadows make some renders taller), so the rows line up.
        let boxH = shots.map(\.1.size.height).max() ?? 0
        func card(_ shot: (String, NSImage)) -> some View {
            VStack(spacing: 10) {
                Image(nsImage: shot.1).frame(height: boxH)
                Text(shot.0.uppercased())
                    .font(.system(size: 13, weight: .bold, design: .rounded)).tracking(1.6)
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        let rows = stride(from: 0, to: shots.count, by: 2).map { Array(shots[$0..<min($0 + 2, shots.count)]) }
        let view = Grid(horizontalSpacing: 48, verticalSpacing: 30) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow { ForEach(Array(row.enumerated()), id: \.offset) { _, shot in card(shot) } }
            }
        }
        .padding(.vertical, 46).padding(.horizontal, 60)
        .background(ReadmeWallpaper())
        write(view, to: out.appendingPathComponent("themes.jpg"), width: 1600)
    }

    @MainActor private static func widgets(_ shots: [NSImage], _ out: URL) {
        let view = VStack(spacing: 30) {
            ForEach(Array(shots.enumerated()), id: \.offset) { _, img in Image(nsImage: img) }
        }
        .padding(.vertical, 50).padding(.horizontal, 70)
        .background(ReadmeWallpaper())
        write(view, to: out.appendingPathComponent("widgets.jpg"), width: 1600)
    }

    // MARK: Helpers

    /// Centre of entry `k` along the bar, in panel coordinates (as computeLayout places it at rest).
    private static func center(of k: Int, _ st: DockState) -> CGFloat {
        let g = st.geo
        var x = g.baseStart + g.pad
        for (i, e) in st.entries.enumerated() {
            if i == k { return x + e.baseWidth / 2 }
            x += e.baseWidth + g.spacing
        }
        return x
    }

    @MainActor private static func dockImage(_ c: DockController, hover: Double?) -> NSImage? {
        c.relayout()
        let st = c.state
        st.visible = true
        st.hovering = hover != nil
        st.mag = hover.map { MagState(x: st.geo.baseStart + st.geo.baseLength * $0, amount: 1, inBand: true) } ?? MagState()
        let size = c.panel.frame.size
        let r = ImageRenderer(content: DockRootView(state: st).frame(width: size.width, height: size.height))
        r.scale = 2
        return r.nsImage
    }

    /// Cuts away the transparent margin around a rendered dock (the panel leaves room for magnification).
    private static func trimmed(_ img: NSImage) -> NSImage {
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return img }
        let w = cg.width, h = cg.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return img }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w where px[(y * w + x) * 4 + 3] > 8 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY,
              let cut = cg.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)) else { return img }
        let scale = CGFloat(w) / img.size.width
        return NSImage(cgImage: cut, size: NSSize(width: CGFloat(cut.width) / scale, height: CGFloat(cut.height) / scale))
    }

    /// Renders at 2x and writes a JPEG scaled to `width` pixels.
    @MainActor private static func write(_ view: some View, to url: URL, width: CGFloat) {
        let r = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        r.scale = 2
        guard let cg = r.cgImage else { print("snapshot-readme: could not render \(url.lastPathComponent)"); return }
        let k = width / CGFloat(cg.width)
        let w = Int(width), h = Int((CGFloat(cg.height) * k).rounded())
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let scaled = ctx.makeImage(),
              let jpg = NSBitmapImageRep(cgImage: scaled).representation(using: .jpeg, properties: [.compressionFactor: 0.86])
        else { return }
        try? jpg.write(to: url)
        print("snapshot-readme: \(url.lastPathComponent) \(w)×\(h)")
    }
}

/// A designed desktop: a deep blue-violet gradient, a few soft glows, an optional glow behind a dock,
/// fine noise (hides banding in the JPEG) and a vignette.
private struct ReadmeWallpaper: View {
    /// Where a dock sits, as a fraction of the picture; a soft light is put behind it.
    var dockGlow: CGPoint? = nil
    var dockGlowWidth: CGFloat = 0.6

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                LinearGradient(colors: [Color(red: 0.13, green: 0.10, blue: 0.40), Color(red: 0.04, green: 0.04, blue: 0.15)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(Color(red: 0.20, green: 0.42, blue: 1.0).opacity(0.50))
                    .frame(width: w * 0.62, height: w * 0.62).position(x: w * 0.90, y: h * 0.05).blur(radius: w * 0.13)
                Circle().fill(Color(red: 0.52, green: 0.30, blue: 1.0).opacity(0.50))
                    .frame(width: w * 0.55, height: w * 0.55).position(x: w * 0.38, y: h * 0.40).blur(radius: w * 0.13)
                Circle().fill(Color(red: 0.86, green: 0.26, blue: 0.62).opacity(0.28))
                    .frame(width: w * 0.5, height: w * 0.5).position(x: w * 0.04, y: h * 1.02).blur(radius: w * 0.12)
                if let g = dockGlow {
                    Ellipse().fill(Color(red: 0.55, green: 0.55, blue: 1.0).opacity(0.38))
                        .frame(width: w * dockGlowWidth, height: h * 0.16)
                        .position(x: w * g.x, y: h * g.y).blur(radius: w * 0.045)
                }
                RadialGradient(colors: [.clear, .black.opacity(0.50)], center: .center,
                               startRadius: max(w, h) * 0.30, endRadius: max(w, h) * 0.78)
                ReadmeNoise().blendMode(.overlay).opacity(0.10)
            }
        }
    }
}

/// A tile of grey noise.
private struct ReadmeNoise: View {
    private static let tile: CGImage? = {
        let n = 256
        guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = ctx.data else { return nil }
        let px = data.bindMemory(to: UInt8.self, capacity: n * n)
        var rng = SystemRandomNumberGenerator()
        for i in 0..<(n * n) { px[i] = UInt8.random(in: 0...255, using: &rng) }
        return ctx.makeImage()
    }()

    var body: some View {
        if let t = Self.tile {
            Image(decorative: t, scale: 2).resizable(resizingMode: .tile)
        }
    }
}

/// A plain menu bar so the hero reads as a Mac desktop.
private struct ReadmeMenuBar: View {
    let height: CGFloat
    var body: some View {
        HStack(spacing: 18) {
            Image(systemName: "apple.logo").font(.system(size: 14, weight: .semibold))
            Text("DockDock").font(.system(size: 13, weight: .bold))
            ForEach(["File", "Edit", "View", "Window", "Help"], id: \.self) { Text($0).font(.system(size: 13)) }
            Spacer()
            Image(systemName: "wifi").font(.system(size: 13, weight: .semibold))
            Image(systemName: "battery.75percent").font(.system(size: 14))
            Text(Date(), format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
                .font(.system(size: 13, weight: .medium))
        }
        .foregroundStyle(.white.opacity(0.92))
        .padding(.horizontal, 18)
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.18))
    }
}
