import AppKit
import SwiftUI
import ScreenCaptureKit
import ApplicationServices

// Window previews: hover a running app in the dock and its windows appear in a small floating panel.
//
// Self-contained on purpose (no other DockDock types), so it also compiles on its own.
// Window list + titles come from Accessibility; thumbnails from ScreenCaptureKit, but only when
// Screen Recording is already granted. The permission prompt is never triggered by hovering.

// MARK: - Public API

extension View {
    /// Attach to the app icon view in the dock. `edge` is the dock edge's raw value: "bottom", "top", "floating", "left" or "right".
    func windowPreview(app: NSRunningApplication?, hovered: Bool, edge: String, enabled: Bool, delay: Double) -> some View {
        background(WPAnchor(app: app, hovered: hovered, edge: WPEdge(edge), enabled: enabled, delay: delay))
    }
}

enum WindowPreview {
    /// True while a preview panel is on screen. Readable from anywhere, e.g. to keep an auto-hiding dock visible.
    nonisolated(unsafe) static var isVisible = false

    /// Hides the preview panel if one is showing.
    @MainActor static func hide() { WindowPreviewController.shared.dismiss() }
}

// MARK: - Geometry

enum WPEdge: Equatable {
    case bottom, top, left, right

    init(_ raw: String) {
        switch raw {
        case "top": self = .top
        case "left": self = .left
        case "right": self = .right
        default: self = .bottom   // "bottom" and "floating"
        }
    }

    /// Left/right docks list windows in a column.
    var vertical: Bool { self == .left || self == .right }
}

struct WPMetrics: Equatable {
    var vertical = false
    var count = 1          // all windows
    var visible = 1        // cards shown without scrolling
    var footer = false     // "Show Thumbnails…" row

    static let margin: CGFloat = 12       // transparent room for the shadow around the content
    static let gap: CGFloat = 16          // icon edge → panel content (covers the dock's hover label)
    static let corner: CGFloat = 14
    static let pad: CGFloat = 8
    static let cardPad: CGFloat = 6
    static let spacing: CGFloat = 4
    static let titleGap: CGFloat = 5
    static let titleH: CGFloat = 15
    static let headerH: CGFloat = 20
    static let sectionGap: CGFloat = 6
    static let footerH: CGFloat = 24
    static let maxVisible = 6

    var thumbW: CGFloat { vertical ? 168 : 192 }
    var thumbH: CGFloat { (thumbW * 0.625).rounded() }
    var cardW: CGFloat { thumbW + 2 * Self.cardPad }
    var cardH: CGFloat { thumbH + 2 * Self.cardPad + Self.titleGap + Self.titleH }
    var cardLength: CGFloat { vertical ? cardH : cardW }

    /// When the list scrolls, part of the next card peeks out as a hint.
    var peek: CGFloat { scrolls ? Self.spacing + (cardLength * 0.4).rounded() : 0 }

    var listSize: CGSize {
        let n = CGFloat(max(1, visible))
        return vertical
            ? CGSize(width: cardW, height: n * cardH + (n - 1) * Self.spacing + peek)
            : CGSize(width: n * cardW + (n - 1) * Self.spacing + peek, height: cardH)
    }

    /// Metrics for `count` windows when the panel content may be `available` points long along the list's axis.
    static func fitting(count: Int, vertical: Bool, footer: Bool, available: CGFloat) -> WPMetrics {
        var m = WPMetrics(vertical: vertical, count: count, visible: 1, footer: footer)
        let room = available - m.chrome
        let fit = Int(((room + spacing) / (m.cardLength + spacing)).rounded(.down))
        m.visible = max(1, min(count, maxVisible, fit))
        while m.visible > 1, (vertical ? m.listSize.height : m.listSize.width) > room + 0.5 {
            m.visible -= 1   // make room for the peeking card
        }
        return m
    }

    /// Space taken by everything except the card list along the list's axis.
    var chrome: CGFloat {
        vertical ? 2 * Self.pad + Self.headerH + Self.sectionGap + (footer ? Self.sectionGap + Self.footerH : 0)
                 : 2 * Self.pad
    }

    var contentSize: CGSize {
        let l = listSize
        let h = 2 * Self.pad + Self.headerH + Self.sectionGap + l.height + (footer ? Self.sectionGap + Self.footerH : 0)
        return CGSize(width: l.width + 2 * Self.pad, height: h)
    }

    var windowSize: CGSize {
        let c = contentSize
        return CGSize(width: c.width + 2 * Self.margin, height: c.height + 2 * Self.margin)
    }

    var scrolls: Bool { count > visible }
}

// MARK: - Window model

struct WPWindow: Identifiable, @unchecked Sendable {
    let id: String
    let windowID: CGWindowID      // 0 when unknown
    let title: String
    let minimized: Bool
    let frame: CGRect             // global, top-left origin (AX / CGWindow coordinates)
    let ax: AXUIElement?
}

/// What one window looked like when read from Accessibility, before it becomes a preview card.
struct WPWindowRecord {
    var subrole: String?
    var size: CGSize
    var origin: CGPoint = .zero
    var minimized = false
    var title = ""
    var windowID: CGWindowID = 0
    var ax: AXUIElement?
}

/// The preview list as plain data (no Accessibility calls), so ordering and the button rules can be self-tested.
enum WPWindowList {
    /// Real windows only (standard or dialog, not tiny), open ones first, minimised ones last, each group in AX order.
    static func build(pid: pid_t, records: [WPWindowRecord]) -> [WPWindow] {
        var open: [WPWindow] = [], minimised: [WPWindow] = []
        for (i, r) in records.enumerated() {
            guard r.subrole == kAXStandardWindowSubrole || r.subrole == kAXDialogSubrole else { continue }
            if r.size != .zero, r.size.width < 50 || r.size.height < 40 { continue }
            let item = WPWindow(id: r.windowID != 0 ? "w\(r.windowID)" : "p\(pid)-\(i)", windowID: r.windowID,
                                title: r.title, minimized: r.minimized,
                                frame: CGRect(origin: r.origin, size: r.size), ax: r.ax)
            if r.minimized { minimised.append(item) } else { open.append(item) }
        }
        return open + minimised
    }

    /// The list after a window was closed: the rest, unchanged. Empty means the preview should close.
    static func removing(_ id: String, from list: [WPWindow]) -> [WPWindow] { list.filter { $0.id != id } }

    /// The list after a window was minimised: it moves to the minimised group, still listed (so the preview stays).
    static func minimising(_ id: String, in list: [WPWindow]) -> [WPWindow] {
        guard let w = list.first(where: { $0.id == id }), !w.minimized else { return list }
        let m = WPWindow(id: w.id, windowID: w.windowID, title: w.title, minimized: true, frame: w.frame, ax: w.ax)
        let rest = list.filter { $0.id != id }
        let firstMin = rest.firstIndex { $0.minimized } ?? rest.count
        return Array(rest[..<firstMin]) + [m] + Array(rest[firstMin...])
    }

    /// Hover buttons need Accessibility (they press the window's own buttons). A minimised window can't be minimised again.
    static func buttons(trusted: Bool, hovered: Bool, minimised: Bool) -> (close: Bool, minimise: Bool) {
        guard trusted, hovered else { return (false, false) }
        return (true, !minimised)
    }

    /// Middle-click closes the window under the pointer, only with Accessibility.
    static func middleClickTarget(trusted: Bool, hoveredID: String?) -> String? { trusted ? hoveredID : nil }
}

@MainActor
final class WPModel: ObservableObject {
    @Published var pid: pid_t = 0
    @Published var appName = ""
    @Published var appIcon: NSImage?
    @Published var windows: [WPWindow] = []
    @Published var thumbs: [String: NSImage] = [:]
    @Published var canCapture = false
    @Published var canClose = true
    /// Left, Right, Fill and the quarters on a hovered card (WindowLayout.swift); off without Accessibility or with the setting off.
    @Published var canLayout = false
    @Published var hoveredID: String?
    @Published var appeared = false
    @Published var scaleAnchor = UnitPoint.bottom
    @Published var metrics = WPMetrics()

    var onSelect: @MainActor (WPWindow) -> Void = { _ in }
    var onClose: @MainActor (WPWindow) -> Void = { _ in }
    var onMinimize: @MainActor (WPWindow) -> Void = { _ in }
    var onLayout: @MainActor (WPWindow, WindowLayoutAction) -> Void = { _, _ in }
    var onRequestAccess: @MainActor () -> Void = {}
}

// MARK: - Anchor (the dock icon)

struct WPAnchor: NSViewRepresentable {
    let app: NSRunningApplication?
    let hovered: Bool
    let edge: WPEdge
    let enabled: Bool
    let delay: Double

    func makeNSView(context: Context) -> WPAnchorView { WPAnchorView() }

    func updateNSView(_ v: WPAnchorView, context: Context) {
        v.app = app
        v.edge = edge
        v.enabled = enabled
        v.delay = delay
        if v.hovered != hovered {
            v.hovered = hovered
            WindowPreviewController.shared.hoverChanged(v)
        } else if hovered {
            WindowPreviewController.shared.anchorUpdated(v)
        }
    }

    static func dismantleNSView(_ v: WPAnchorView, coordinator: ()) {
        WindowPreviewController.shared.anchorGone(v)
    }
}

final class WPAnchorView: NSView {
    var app: NSRunningApplication?
    var hovered = false
    var edge = WPEdge.bottom
    var enabled = true
    var delay = 0.5

    var screenRect: NSRect? {
        guard let w = window else { return nil }
        return w.convertToScreen(convert(bounds, to: nil))
    }

    var eligible: Bool {
        guard enabled, let app, !app.isTerminated else { return false }
        return app.activationPolicy == .regular
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // never take clicks from the dock

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { WindowPreviewController.shared.anchorGone(self) }
    }
}

// MARK: - Controller

@MainActor
final class WindowPreviewController {
    static let shared = WindowPreviewController()

    private enum Phase { case hidden, shown, fadingOut }

    private weak var hoverAnchor: WPAnchorView?      // icon under the cursor (any running app)
    private weak var pendingAnchor: WPAnchorView?    // icon whose show timer is running
    private weak var shownAnchor: WPAnchorView?      // icon the panel belongs to
    private weak var suppressedAnchor: WPAnchorView? // dismissed by a click/Escape: no preview until hover ends
    private var shownRect = NSRect.zero
    private var shownEdge = WPEdge.bottom
    private var shownScreen: NSScreen?

    fileprivate(set) var panel: WPPanel?
    private var model: WPModel?
    private var phase = Phase.hidden
    private var generation = 0
    private var requestID = 0

    private var showTimer: Timer?
    private var prefetchTimer: Timer?
    private var pollTimer: Timer?
    private var purgeTimer: Timer?
    private var leftSince: Date?
    private var springUntil = Date.distantPast
    private var monitors: [Any] = []
    private var dismissal: TransientDismissal?

    private var thumbCache: [String: (image: CGImage, at: Date)] = [:]
    private var prefetch: (pid: pid_t, task: Task<[String: CGImage], Never>)?
    private static let cacheLifetime: TimeInterval = 2.5
    private static let swapDelay: TimeInterval = 0.12
    private static let hideGrace: TimeInterval = 0.3

    private var isShown: Bool { phase == .shown }

    private init() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { WindowPreviewController.shared.hide() }
        }
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { WindowPreviewController.shared.hide() }
        }
        ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { note in
            let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated { WindowPreviewController.shared.appTerminated(pid) }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { WindowPreviewController.shared.hide() }
        }
    }

    // MARK: Hover input

    func hoverChanged(_ v: WPAnchorView) {
        let now = Date()
        if v.hovered {
            hoverAnchor = v
            if v === suppressedAnchor { return }
            if isShown, shownAnchor === v { cancelShow(); leftSince = nil; return }
            guard v.eligible else {
                cancelShow()
                if isShown { hide(spring: true) }
                if now < springUntil { springUntil = .distantFuture }   // keep "spring" while gliding over the dock
                return
            }
            let springing = isShown || now < springUntil
            scheduleShow(v, after: springing ? Self.swapDelay : max(0, v.delay))
        } else {
            if suppressedAnchor === v { suppressedAnchor = nil }
            if hoverAnchor === v {
                hoverAnchor = nil
                if springUntil > now { springUntil = now.addingTimeInterval(0.6) }
            }
            if pendingAnchor === v { cancelShow() }
            // A visible panel hides from the poll timer after the grace period.
        }
    }

    /// Called on every dock re-render while hovered: must stay cheap.
    func anchorUpdated(_ v: WPAnchorView) {
        guard shownAnchor === v || pendingAnchor === v else { return }
        if !v.eligible || (shownAnchor === v && v.app?.processIdentifier != model?.pid) {
            if pendingAnchor === v { cancelShow() }
            if shownAnchor === v { hide() }
        }
    }

    func anchorGone(_ v: WPAnchorView) {
        if hoverAnchor === v { hoverAnchor = nil }
        if pendingAnchor === v { cancelShow() }
        if suppressedAnchor === v { suppressedAnchor = nil }
        // The icon it hangs from is gone (the app quit, the item was removed, its dock was deleted).
        if shownAnchor === v { hide(spring: false) }
    }

    private func appTerminated(_ pid: pid_t?) {
        if let pid, pid == model?.pid { hide() }
        if let pid, prefetch?.pid == pid { prefetch = nil }
    }

    // MARK: Timers

    private func scheduleShow(_ v: WPAnchorView, after delay: TimeInterval) {
        cancelShow()
        pendingAnchor = v
        let t = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.showTimerFired() }
        }
        RunLoop.main.add(t, forMode: .common)
        showTimer = t
        if delay > 0.25 {
            let p = Timer(timeInterval: 0.12, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.startPrefetch() }
            }
            RunLoop.main.add(p, forMode: .common)
            prefetchTimer = p
        }
    }

    private func cancelShow() {
        showTimer?.invalidate(); showTimer = nil
        prefetchTimer?.invalidate(); prefetchTimer = nil
        pendingAnchor = nil
    }

    private func showTimerFired() {
        guard let v = pendingAnchor, hoverAnchor === v, v.eligible else { cancelShow(); return }
        cancelShow()
        // Swapping while the cursor travels across the panel's own area would be jarring.
        if isShown, let p = panel, p.frame.contains(NSEvent.mouseLocation) { return }
        present(v)
    }

    // MARK: Show / hide

    private func present(_ v: WPAnchorView) {
        guard let app = v.app else { return }
        let ax = AXIsProcessTrusted()
        let sc = CGPreflightScreenCaptureAccess()   // never prompts
        guard ax || sc else { return }
        requestID += 1
        let rid = requestID
        let pid = app.processIdentifier
        pendingAnchor = nil
        let target = WeakAnchor(v)
        Task { @MainActor [weak self] in
            let list = await Task.detached(priority: .userInitiated) {
                await WPWindowSource.windows(pid: pid, useAX: ax, useSC: sc)
            }.value
            guard let self, rid == self.requestID, let v = target.view, v.eligible,
                  self.hoverAnchor === v || (self.isShown && self.shownAnchor === v) else { return }
            guard !list.isEmpty else {
                if self.isShown { self.hide(spring: true) }
                return
            }
            self.show(list, anchor: v, canCapture: sc, canClose: ax)
        }
    }

    /// Shows `list` next to `v` (normally reached through `present`; internal so a test harness can feed fake windows).
    func show(_ list: [WPWindow], anchor v: WPAnchorView, canCapture: Bool, canClose: Bool) {
        guard let app = v.app, let rect = v.screenRect else { return }
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: rect.midX, y: rect.midY)) }
            ?? v.window?.screen ?? NSScreen.main
        guard let screen else { return }

        let model = self.model ?? makeModel()
        let pid = app.processIdentifier
        if model.pid != pid { model.thumbs = [:] }
        model.pid = pid
        model.appName = app.localizedName ?? ""
        model.appIcon = app.icon
        model.windows = list
        model.canCapture = canCapture
        model.canClose = canClose
        model.canLayout = canClose && Store.shared.settings.windowLayout
        model.hoveredID = nil

        shownAnchor = v
        shownRect = rect
        shownEdge = v.edge
        shownScreen = screen
        leftSince = nil
        layoutPanel()

        if !isShown {
            let p = panel ?? makePanel(model)
            ScreenSharingPrivacy.apply(to: p, hidden: Store.shared.settings.hideFromScreenSharing)
            generation += 1   // cancels a pending teardown
            if phase == .hidden {
                model.appeared = false
                p.orderFrontRegardless()
                Task { @MainActor in
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) { model.appeared = true }
                }
            } else {
                p.orderFrontRegardless()
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) { model.appeared = true }
            }
            phase = .shown
            WindowPreview.isVisible = true
            startTracking()
        }
        applyCachedThumbs()
        loadThumbnails(pid: pid, windows: list)
    }

    /// Sizes and places the panel for the current model next to `shownRect`.
    private func layoutPanel() {
        guard let model, let panel, let screen = shownScreen else { return }
        let edge = shownEdge
        let bounds = Self.usableBounds(screen)
        let m = WPMetrics.fitting(count: model.windows.count, vertical: edge.vertical, footer: !model.canCapture,
                                  available: edge.vertical ? bounds.height : bounds.width)
        let placed = Self.place(content: m.contentSize, anchor: shownRect, edge: edge, bounds: bounds)
        model.metrics = m
        model.scaleAnchor = placed.scaleAnchor
        panel.setFrame(placed.frame, display: true)
    }

    private func makePanel(_ model: WPModel) -> WPPanel {
        let p = WPPanel()
        let host = WPHostingView(rootView: WPPanelView(model: model))
        host.sizingOptions = []
        p.contentView = host
        panel = p
        layoutPanel()
        return p
    }

    private func makeModel() -> WPModel {
        let m = WPModel()
        m.onSelect = { [weak self] w in self?.select(w) }
        m.onClose = { [weak self] w in self?.close(w) }
        m.onMinimize = { [weak self] w in self?.minimize(w) }
        m.onLayout = { [weak self] w, a in self?.layout(w, a) }
        m.onRequestAccess = { [weak self] in
            self?.dismiss()
            WPWindowSource.requestScreenRecording()
        }
        model = m
        return m
    }

    /// Hides the panel. `spring` keeps quick re-show armed (moving to another icon).
    func hide(spring: Bool = true) {
        cancelShow()
        guard phase == .shown, let model else { return }
        phase = .fadingOut
        generation += 1
        let g = generation
        stopTracking()
        shownAnchor = nil
        leftSince = nil
        springUntil = spring ? Date().addingTimeInterval(0.6) : .distantPast
        WindowPreview.isVisible = false
        withAnimation(.easeIn(duration: 0.12)) { model.appeared = false }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let self, self.generation == g, self.phase == .fadingOut else { return }
            self.teardown()
        }
    }

    /// Escape, a click elsewhere, or an action in the panel: hide and stay quiet until the cursor leaves the icon.
    func dismiss() {
        suppressedAnchor = hoverAnchor
        hide(spring: false)
    }

    private func teardown() {
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel?.close()
        panel = nil
        model = nil
        phase = .hidden
        shownScreen = nil
        purgeTimer?.invalidate()
        let t = Timer(timeInterval: Self.cacheLifetime + 0.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.phase == .hidden else { return }
                self.thumbCache.removeAll()
                self.prefetch = nil
            }
        }
        RunLoop.main.add(t, forMode: .common)
        purgeTimer = t
    }

    // MARK: Tracking while visible

    private func startTracking() {
        stopTracking()
        let poll = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(poll, forMode: .common)
        pollTimer = poll

        // A click elsewhere (a click on the dock itself too) or Esc: the shared rules for transient surfaces. This panel
        // already watches Spaces, app switches and displays itself (see `init`).
        let d = TransientDismissal(label: "preview", dockClicks: .immediate,
                                   isOwned: { w in MainActor.assumeIsolated { WindowPreviewController.shared.panel === w } },
                                   watchSystem: false,
                                   dismiss: { _ in MainActor.assumeIsolated { WindowPreviewController.shared.dismiss() } })
        d.start()
        dismissal = d
        // Middle-click on a thumbnail closes that window (needs Accessibility, like the close button).
        if let m = NSEvent.addLocalMonitorForEvents(matching: .otherMouseUp, handler: { e in
            guard e.buttonNumber == 2 else { return e }
            let number = e.window?.windowNumber
            let handled = MainActor.assumeIsolated { WindowPreviewController.shared.middleClick(windowNumber: number) }
            return handled ? nil : e
        }) { monitors.append(m) }
        // A plain mouse wheel only scrolls vertically: turn it sideways over a horizontal, scrolling list.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { e in
            guard !e.hasPreciseScrollingDeltas, e.scrollingDeltaX == 0, e.scrollingDeltaY != 0 else { return e }
            let number = e.window?.windowNumber
            let sideways = MainActor.assumeIsolated { WindowPreviewController.shared.wantsSidewaysWheel(windowNumber: number) }
            guard sideways, let cg = e.cgEvent?.copy() else { return e }
            let pairs: [(CGEventField, CGEventField)] = [
                (.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2),
                (.scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2),
                (.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2),
            ]
            for (v, h) in pairs {
                let d = cg.getIntegerValueField(v)
                cg.setIntegerValueField(h, value: d)
                cg.setIntegerValueField(v, value: 0)
            }
            return NSEvent(cgEvent: cg) ?? e
        }) { monitors.append(m) }
    }

    private func wantsSidewaysWheel(windowNumber: Int?) -> Bool {
        guard let panel, windowNumber == panel.windowNumber, let m = model?.metrics else { return false }
        return m.scrolls && !m.vertical
    }

    private func middleClick(windowNumber: Int?) -> Bool {
        guard let panel, windowNumber == panel.windowNumber, let model,
              let id = WPWindowList.middleClickTarget(trusted: model.canClose, hoveredID: model.hoveredID),
              let w = model.windows.first(where: { $0.id == id }) else { return false }
        close(w)
        return true
    }

    private func stopTracking() {
        pollTimer?.invalidate(); pollTimer = nil
        dismissal?.stop(); dismissal = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    private func poll() {
        guard isShown, let panel else { return }
        let mouse = NSEvent.mouseLocation
        let overPanel = panel.frame.contains(mouse)
        if !overPanel, model?.hoveredID != nil { model?.hoveredID = nil }

        var inside = overPanel || (shownAnchor != nil && hoverAnchor === shownAnchor)
        if !inside {
            let icon = shownAnchor?.screenRect ?? shownRect
            inside = icon.insetBy(dx: -2, dy: -2).contains(mouse)
                || Self.bridge(icon: icon, panel: panel.frame, edge: shownEdge).contains(mouse)
        }
        if inside { leftSince = nil; return }
        // Another eligible icon is hovered: its (short) show timer swaps the preview.
        if let h = hoverAnchor, h.eligible, h !== suppressedAnchor, pendingAnchor === h { return }
        let now = Date()
        if let since = leftSince {
            if now.timeIntervalSince(since) >= Self.hideGrace { hide(spring: true) }
        } else {
            leftSince = now
        }
    }

    // MARK: Actions

    private func select(_ w: WPWindow) {
        guard let pid = model?.pid else { return }
        dismiss()
        DispatchQueue.global(qos: .userInteractive).async { WPWindowSource.focus(w, pid: pid) }
    }

    private func close(_ w: WPWindow) {
        guard let model else { return }
        DispatchQueue.global(qos: .userInteractive).async { WPWindowSource.close(w) }
        applyEdit(WPWindowList.removing(w.id, from: model.windows))
    }

    /// Tiles the window (Left, Right, Fill …) and puts the preview away, like choosing it from the green button's menu.
    private func layout(_ w: WPWindow, _ action: WindowLayoutAction) {
        guard let ax = w.ax else { return }
        WindowLayout.perform(action, on: ax, activate: NSRunningApplication(processIdentifier: model?.pid ?? 0))
        dismiss()
    }

    private func minimize(_ w: WPWindow) {
        guard let model else { return }
        DispatchQueue.global(qos: .userInteractive).async { WPWindowSource.minimize(w) }
        applyEdit(WPWindowList.minimising(w.id, in: model.windows))
    }

    /// Shows `list` in place after a close or minimise; with no windows left the preview closes.
    private func applyEdit(_ list: [WPWindow]) {
        guard let model else { return }
        let pid = model.pid
        withAnimation(.easeOut(duration: 0.15)) {
            model.windows = list
            model.hoveredID = nil
        }
        if list.isEmpty { hide(spring: false); return }
        layoutPanel()
        // Re-read after the app had time to act (it may also have refused, e.g. unsaved changes).
        let ax = AXIsProcessTrusted(), sc = CGPreflightScreenCaptureAccess()
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            let list = await Task.detached(priority: .userInitiated) {
                await WPWindowSource.windows(pid: pid, useAX: ax, useSC: sc)
            }.value
            guard let self, self.isShown, let model = self.model, model.pid == pid else { return }
            if list.isEmpty { self.hide(spring: false); return }
            if list.map(\.id) != model.windows.map(\.id) || list.map(\.minimized) != model.windows.map(\.minimized) {
                model.windows = list
                self.layoutPanel()
                self.applyCachedThumbs()
                self.loadThumbnails(pid: pid, windows: list)
            }
        }
    }

    // MARK: Thumbnails

    private func pixelBox() -> CGSize {
        let m = model?.metrics ?? WPMetrics(vertical: shownEdge.vertical)
        let scale = shownScreen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        return CGSize(width: m.thumbW * scale, height: m.thumbH * scale)
    }

    private func startPrefetch() {
        prefetchTimer = nil
        guard let v = pendingAnchor, let app = v.app, CGPreflightScreenCaptureAccess() else { return }
        let pid = app.processIdentifier
        if prefetch?.pid == pid { return }
        let ax = AXIsProcessTrusted()
        let scale = v.window?.screen?.backingScaleFactor ?? 2
        let m = WPMetrics(vertical: v.edge.vertical)
        let box = CGSize(width: m.thumbW * scale, height: m.thumbH * scale)
        let task = Task.detached(priority: .utility) { () -> [String: CGImage] in
            let list = await WPWindowSource.windows(pid: pid, useAX: ax, useSC: true)
            return await WPWindowSource.captureThumbnails(pid: pid, windows: list, maxPixels: box)
        }
        prefetch = (pid, task)
        Task { @MainActor [weak self] in
            let result = await task.value
            guard let self else { return }
            self.store(result)
            if self.prefetch?.pid == pid { self.prefetch = nil }
        }
    }

    private func store(_ images: [String: CGImage]) {
        let now = Date()
        for (k, img) in images { thumbCache[k] = (img, now) }
        applyCachedThumbs()
    }

    private func cachedThumb(_ id: String) -> CGImage? {
        guard let e = thumbCache[id] else { return nil }
        if Date().timeIntervalSince(e.at) > Self.cacheLifetime { thumbCache[id] = nil; return nil }
        return e.image
    }

    private func applyCachedThumbs() {
        guard let model, model.canCapture else { return }
        let scale = shownScreen?.backingScaleFactor ?? 2
        var changed = model.thumbs
        for w in model.windows where changed[w.id] == nil {
            if let cg = cachedThumb(w.id) {
                changed[w.id] = NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width) / scale, height: CGFloat(cg.height) / scale))
            }
        }
        if changed.count != model.thumbs.count {
            withAnimation(.easeOut(duration: 0.15)) { model.thumbs = changed }
        }
    }

    private func loadThumbnails(pid: pid_t, windows: [WPWindow]) {
        guard model?.canCapture == true, CGPreflightScreenCaptureAccess() else { return }
        let missing = windows.filter { !$0.minimized && cachedThumb($0.id) == nil }
        guard !missing.isEmpty else { return }
        let box = pixelBox()
        let pending = prefetch?.pid == pid ? prefetch?.task : nil
        Task { @MainActor [weak self] in
            if let pending {
                let early = await pending.value
                self?.store(early)
            }
            guard let self, self.isShown, self.model?.pid == pid else { return }
            let still = missing.filter { self.cachedThumb($0.id) == nil }
            guard !still.isEmpty else { return }
            let images = await Task.detached(priority: .userInitiated) {
                await WPWindowSource.captureThumbnails(pid: pid, windows: still, maxPixels: box)
            }.value
            self.store(images)
        }
    }

    // MARK: Placement helpers

    /// The screen minus the menu bar, inset a little.
    static func usableBounds(_ screen: NSScreen) -> NSRect {
        var b = screen.frame
        b.size.height -= max(0, screen.frame.maxY - screen.visibleFrame.maxY)
        return b.insetBy(dx: 8, dy: 8)
    }

    /// Window frame (content + shadow margin) next to the icon, kept on screen, plus the scale-in anchor.
    static func place(content: CGSize, anchor a: NSRect, edge: WPEdge, bounds: NSRect) -> (frame: NSRect, scaleAnchor: UnitPoint) {
        let g = WPMetrics.gap
        let w = content.width, h = content.height
        var o: NSPoint
        switch edge {
        case .bottom: o = NSPoint(x: a.midX - w / 2, y: a.maxY + g)
        case .top: o = NSPoint(x: a.midX - w / 2, y: a.minY - g - h)
        case .left: o = NSPoint(x: a.maxX + g, y: a.midY - h / 2)
        case .right: o = NSPoint(x: a.minX - g - w, y: a.midY - h / 2)
        }
        o.x = max(bounds.minX, min(o.x, bounds.maxX - w))
        o.y = max(bounds.minY, min(o.y, bounds.maxY - h))
        let r = NSRect(origin: o, size: content)
        let ux = max(0, min(1, (a.midX - r.minX) / w))
        let uy = max(0, min(1, 1 - (a.midY - r.minY) / h))   // SwiftUI y grows downwards
        let unit: UnitPoint
        switch edge {
        case .bottom: unit = UnitPoint(x: ux, y: 1)
        case .top: unit = UnitPoint(x: ux, y: 0)
        case .left: unit = UnitPoint(x: 0, y: uy)
        case .right: unit = UnitPoint(x: 1, y: uy)
        }
        return (r.insetBy(dx: -WPMetrics.margin, dy: -WPMetrics.margin), unit)
    }

    /// The strip between the icon and the panel, so moving the cursor across it doesn't count as leaving.
    static func bridge(icon i: NSRect, panel p: NSRect, edge: WPEdge) -> NSRect {
        switch edge {
        case .bottom: return NSRect(x: p.minX, y: i.minY, width: p.width, height: max(0, p.minY - i.minY))
        case .top: return NSRect(x: p.minX, y: p.maxY, width: p.width, height: max(0, i.maxY - p.maxY))
        case .left: return NSRect(x: i.minX, y: p.minY, width: max(0, p.minX - i.minX), height: p.height)
        case .right: return NSRect(x: p.maxX, y: p.minY, width: max(0, i.maxX - p.maxX), height: p.height)
        }
    }
}

/// Weak box so an anchor view can be handed to a Task without keeping it alive.
private final class WeakAnchor: @unchecked Sendable {
    weak var view: WPAnchorView?
    init(_ v: WPAnchorView) { view = v }
}

// MARK: - Window sources (Accessibility + ScreenCaptureKit), safe to call off the main thread

enum WPWindowSource {
    private typealias GetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    /// `_AXUIElementGetWindow` maps an AX window to its CGWindowID. Looked up at runtime; matching falls back to title + frame.
    private static let getWindowID: GetWindowFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(sym, to: GetWindowFn.self)
    }()

    /// The app's windows on the current Space (plus minimised ones). AX first; ScreenCaptureKit only if AX isn't trusted.
    static func windows(pid: pid_t, useAX: Bool, useSC: Bool) async -> [WPWindow] {
        if useAX, let list = axWindows(pid: pid) { return list }
        if useSC { return await scWindows(pid: pid) }
        return []
    }

    static func axWindows(pid: pid_t) -> [WPWindow]? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.6)
        guard let list = copy(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        var records: [WPWindowRecord] = []
        for w in list {
            AXUIElementSetMessagingTimeout(w, 0.6)
            var wid: CGWindowID = 0
            if let f = getWindowID, f(w, &wid) != .success { wid = 0 }
            records.append(WPWindowRecord(subrole: copy(w, kAXSubroleAttribute) as? String,
                                          size: size(copy(w, kAXSizeAttribute)),
                                          origin: point(copy(w, kAXPositionAttribute)),
                                          minimized: (copy(w, kAXMinimizedAttribute) as? Bool) ?? false,
                                          title: (copy(w, kAXTitleAttribute) as? String) ?? "",
                                          windowID: wid, ax: w))
        }
        return WPWindowList.build(pid: pid, records: records)
    }

    /// Fallback without Accessibility: normal-level windows that are on screen (current Space).
    static func scWindows(pid: pid_t) async -> [WPWindow] {
        await shareableWindows(pid: pid)
            .filter { $0.windowLayer == 0 && $0.isOnScreen && $0.frame.width >= 50 && $0.frame.height >= 40 }
            .map { WPWindow(id: "w\($0.windowID)", windowID: $0.windowID, title: $0.title ?? "",
                            minimized: false, frame: $0.frame, ax: nil) }
    }

    /// Only call when `CGPreflightScreenCaptureAccess()` is true: otherwise this would trigger the system prompt.
    private static func shareableWindows(pid: pid_t) async -> [SCWindow] {
        guard CGPreflightScreenCaptureAccess(),
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        else { return [] }
        return content.windows.filter { $0.owningApplication?.processID == pid }
    }

    /// Captures thumbnails (aspect-fit into `maxPixels`) for the windows that are visible. Keyed by `WPWindow.id`.
    static func captureThumbnails(pid: pid_t, windows: [WPWindow], maxPixels: CGSize) async -> [String: CGImage] {
        let wanted = windows.filter { !$0.minimized }
        guard !wanted.isEmpty, CGPreflightScreenCaptureAccess() else { return [:] }
        let sc = await shareableWindows(pid: pid)
        var jobs: [(String, SCWindow)] = []
        for w in wanted {
            let match = w.windowID != 0
                ? sc.first { $0.windowID == w.windowID }
                : sc.first { ($0.title ?? "") == w.title && abs($0.frame.minX - w.frame.minX) < 2
                    && abs($0.frame.minY - w.frame.minY) < 2 && abs($0.frame.width - w.frame.width) < 2 }
            if let match, match.isOnScreen { jobs.append((w.id, match)) }
        }
        return await withTaskGroup(of: (String, CGImage?).self) { group in
            for (id, win) in jobs {
                group.addTask { (id, await capture(win, maxPixels: maxPixels)) }
            }
            var out: [String: CGImage] = [:]
            for await (id, image) in group { if let image { out[id] = image } }
            return out
        }
    }

    private static func capture(_ w: SCWindow, maxPixels: CGSize) async -> CGImage? {
        let f = w.frame
        guard f.width >= 1, f.height >= 1 else { return nil }
        let s = min(maxPixels.width / f.width, maxPixels.height / f.height)
        let cfg = SCStreamConfiguration()
        cfg.width = max(1, Int((f.width * s).rounded()))
        cfg.height = max(1, Int((f.height * s).rounded()))
        cfg.showsCursor = false
        cfg.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: w)
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
    }

    /// Unminimise + raise the window, then bring its app to the front.
    static func focus(_ w: WPWindow, pid: pid_t) {
        let app = NSRunningApplication(processIdentifier: pid)
        if app?.isHidden == true { app?.unhide() }
        if let ax = w.ax {
            if w.minimized { AXUIElementSetAttributeValue(ax, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
            AXUIElementPerformAction(ax, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(ax, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
        app?.activate(options: [])
        if w.ax != nil {
            // A hung app must not hold the main thread for the default 6 s.
            let appEl = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appEl, 0.6)
            AXUIElementSetAttributeValue(appEl, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        }
        if let ax = w.ax { AXUIElementPerformAction(ax, kAXRaiseAction as CFString) }
    }

    /// Presses the window's close button (the app may still ask to save).
    static func close(_ w: WPWindow) { press(w, kAXCloseButtonAttribute) }

    /// Presses the window's minimise button; windows without one (some dialogs) are minimised through the attribute.
    static func minimize(_ w: WPWindow) {
        if !press(w, kAXMinimizeButtonAttribute), let ax = w.ax {
            AXUIElementSetAttributeValue(ax, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        }
    }

    @discardableResult
    private static func press(_ w: WPWindow, _ buttonAttribute: String) -> Bool {
        guard let ax = w.ax, let button = copy(ax, buttonAttribute),
              CFGetTypeID(button) == AXUIElementGetTypeID() else { return false }
        return AXUIElementPerformAction(unsafeBitCast(button, to: AXUIElement.self), kAXPressAction as CFString) == .success
    }

    /// Shows the system prompt (first time only) and opens Privacy & Security → Screen Recording.
    @MainActor static func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func copy(_ e: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, attribute as CFString, &v) == .success ? v : nil
    }

    private static func axValue(_ ref: CFTypeRef?) -> AXValue? {
        guard let ref, CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        return unsafeBitCast(ref, to: AXValue.self)
    }

    private static func point(_ ref: CFTypeRef?) -> CGPoint {
        var p = CGPoint.zero
        guard let v = axValue(ref), AXValueGetValue(v, .cgPoint, &p) else { return .zero }
        return p
    }

    private static func size(_ ref: CFTypeRef?) -> CGSize {
        var s = CGSize.zero
        guard let v = axValue(ref), AXValueGetValue(v, .cgSize, &s) else { return .zero }
        return s
    }
}

// MARK: - Panel

final class WPPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 200, height: 160),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isFloatingPanel = true   // before `level`: setting it resets the level to .floating
        level = .popUpMenu
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isMovable = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        animationBehavior = .none
        isReleasedWhenClosed = false
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class WPHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - SwiftUI content

struct WPPanelView: View {
    @ObservedObject var model: WPModel
    /// False when rendered with ImageRenderer (no AppKit-backed views: vibrancy, scroll view, hover tracking).
    var interactive = true
    @Environment(\.colorScheme) private var scheme

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: WPMetrics.corner, style: .continuous) }

    var body: some View {
        let m = model.metrics
        VStack(alignment: .leading, spacing: WPMetrics.sectionGap) {
            header
            cards(m)
            if m.footer { footer(m) }
        }
        .padding(WPMetrics.pad)
        .frame(width: m.contentSize.width, height: m.contentSize.height, alignment: .topLeading)
        .background { background }
        .clipShape(shape)
        .overlay(shape.strokeBorder(scheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.10), lineWidth: 0.5))
        .compositingGroup()
        .shadow(color: .black.opacity(scheme == .dark ? 0.40 : 0.22), radius: 8, y: 3)
        .scaleEffect(model.appeared ? 1 : 0.94, anchor: model.scaleAnchor)
        .opacity(model.appeared ? 1 : 0)
        .padding(WPMetrics.margin)
        .frame(width: m.windowSize.width, height: m.windowSize.height)
    }

    @ViewBuilder private var background: some View {
        if interactive {
            WPVibrancy()
        } else {
            // ImageRenderer can't draw NSVisualEffectView; approximate the popover material.
            scheme == .dark ? Color(white: 0.16).opacity(0.94) : Color(white: 0.97).opacity(0.94)
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            if let icon = model.appIcon {
                Image(nsImage: icon).resizable().interpolation(.high).frame(width: 16, height: 16)
            }
            Text(model.appName)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 6)
            Text(model.windows.count == 1 ? "1 window" : "\(model.windows.count) windows")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, WPMetrics.cardPad)
        .frame(height: WPMetrics.headerH)
    }

    @ViewBuilder private func cards(_ m: WPMetrics) -> some View {
        let list = m.listSize
        if m.scrolls && interactive {
            ScrollView(m.vertical ? .vertical : .horizontal, showsIndicators: false) { stack(m) }
                .frame(width: list.width, height: list.height)
                .mask(edgeFade(m))
        } else {
            stack(m).frame(width: list.width, height: list.height, alignment: .topLeading).clipped()
                .mask(edgeFade(m))
        }
    }

    /// Fades the far end of a scrolling list, where the next card peeks out.
    private func edgeFade(_ m: WPMetrics) -> LinearGradient {
        let length = m.vertical ? m.listSize.height : m.listSize.width
        let fade = m.scrolls ? min(0.5, 28 / max(1, length)) : 0
        return LinearGradient(stops: [.init(color: .black, location: 0),
                                      .init(color: .black, location: 1 - fade),
                                      .init(color: .black.opacity(m.scrolls ? 0 : 1), location: 1)],
                              startPoint: m.vertical ? .top : .leading,
                              endPoint: m.vertical ? .bottom : .trailing)
    }

    @ViewBuilder private func stack(_ m: WPMetrics) -> some View {
        if m.vertical {
            VStack(spacing: WPMetrics.spacing) { ForEach(model.windows) { card($0, m) } }
        } else {
            HStack(spacing: WPMetrics.spacing) { ForEach(model.windows) { card($0, m) } }
        }
    }

    private func card(_ w: WPWindow, _ m: WPMetrics) -> some View {
        let model = self.model
        return WPCard(window: w,
                      image: model.canCapture ? model.thumbs[w.id] : nil,
                      appIcon: model.appIcon,
                      fallbackTitle: model.appName,
                      hovered: model.hoveredID == w.id,
                      canClose: model.canClose,
                      metrics: m,
                      interactive: interactive,
                      onSelect: { model.onSelect(w) },
                      onClose: { model.onClose(w) },
                      onMinimize: { model.onMinimize(w) },
                      layoutActions: model.canLayout && !w.minimized && w.ax != nil ? WindowLayoutAction.previewStrip : [],
                      onLayout: { model.onLayout(w, $0) },
                      onHover: { inside in
                          if inside { model.hoveredID = w.id } else if model.hoveredID == w.id { model.hoveredID = nil }
                      })
    }

    private func footer(_ m: WPMetrics) -> some View {
        let roomy = m.contentSize.width >= 380
        return HStack(spacing: 6) {
            if roomy {
                Image(systemName: "eye.slash")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("Thumbnails need Screen Recording access")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 6)
            }
            Button("Show Thumbnails…") { model.onRequestAccess() }
                .buttonStyle(WPPillButtonStyle())
        }
        .padding(.horizontal, WPMetrics.cardPad)
        .frame(maxWidth: .infinity, alignment: roomy ? .leading : .center)
        .frame(height: WPMetrics.footerH)
    }
}

struct WPCard: View {
    let window: WPWindow
    let image: NSImage?
    let appIcon: NSImage?
    let fallbackTitle: String
    let hovered: Bool
    let canClose: Bool
    let metrics: WPMetrics
    let interactive: Bool
    let onSelect: @MainActor () -> Void
    let onClose: @MainActor () -> Void
    let onMinimize: @MainActor () -> Void
    var layoutActions: [WindowLayoutAction] = []
    var onLayout: @MainActor (WindowLayoutAction) -> Void = { _ in }
    let onHover: @MainActor (Bool) -> Void

    private var title: String { window.title.isEmpty ? fallbackTitle : window.title }

    var body: some View {
        VStack(spacing: WPMetrics.titleGap) {
            thumbnail
                .frame(width: metrics.thumbW, height: metrics.thumbH)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(window.minimized ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: metrics.thumbW, height: WPMetrics.titleH)
        }
        .padding(WPMetrics.cardPad)
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(hovered ? 0.11 : 0))
        }
        .overlay(alignment: .topLeading) {
            let shown = WPWindowList.buttons(trusted: canClose, hovered: hovered, minimised: window.minimized)
            if shown.close {
                HStack(spacing: 5) {
                    lightButton("xmark", Color(red: 1.0, green: 0.37, blue: 0.34), onClose)
                    if shown.minimise { lightButton("minus", Color(red: 1.0, green: 0.74, blue: 0.18), onMinimize) }
                }
                .padding(.top, 1).padding(.leading, 1)
            }
        }
        .overlay(alignment: .top) {
            if hovered, !layoutActions.isEmpty {
                layoutStrip.padding(.top, WPMetrics.cardPad + metrics.thumbH * 0.36)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onTapGesture { onSelect() }
        .background { if interactive { WPHoverTracker(onChange: onHover) } }
    }

    /// Window layout buttons over the thumbnail while it is hovered: one click tiles the window.
    private var layoutStrip: some View {
        HStack(spacing: 2) {
            ForEach(layoutActions) { a in
                Button { onLayout(a) } label: {
                    Image(systemName: a.symbol)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white)
                        .frame(width: 24, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(a.title)
            }
        }
        .padding(.horizontal, 5).padding(.vertical, 3)
        .background(Capsule().fill(Color.black.opacity(0.62)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
    }

    /// The window's (or image's) shape, aspect-fit into the thumbnail box.
    private var fittedSize: CGSize {
        let box = CGSize(width: metrics.thumbW, height: metrics.thumbH)
        var src = image?.size ?? window.frame.size
        if src.width < 1 || src.height < 1 { src = box }
        let aspect = max(0.5, min(2.6, src.width / src.height))
        let w = min(box.width, box.height * aspect)
        return CGSize(width: w.rounded(), height: (w / aspect).rounded())
    }

    private var thumbnail: some View {
        let size = fittedSize
        let r = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size.width, height: size.height)
                    .clipShape(r)
                    .overlay(r.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.22), radius: 2.5, y: 1)
                    .transition(.opacity)
            } else {
                r.fill(Color.primary.opacity(0.07))
                    .overlay(r.strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5))
                    .overlay {
                        if let appIcon {
                            Image(nsImage: appIcon)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: min(48, size.height * 0.5), height: min(48, size.height * 0.5))
                        }
                    }
                    .frame(width: size.width, height: size.height)
            }
        }
        .opacity(window.minimized ? 0.55 : 1)
        .overlay(alignment: .bottom) {
            if window.minimized { minimizedBadge.padding(.bottom, max(6, (metrics.thumbH - size.height) / 2 + 6)) }
        }
    }

    private var minimizedBadge: some View {
        HStack(spacing: 3) {
            Image(systemName: "dock.arrow.down.rectangle").font(.system(size: 9, weight: .semibold))
            Text("Minimised").font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(Capsule().fill(Color.black.opacity(0.55)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
    }

    /// A small traffic-light dot with its glyph.
    private func lightButton(_ symbol: String, _ color: Color, _ action: @escaping @MainActor () -> Void) -> some View {
        Button { action() } label: {
            Image(systemName: symbol)
                .font(.system(size: 7, weight: .heavy))
                .foregroundStyle(Color.black.opacity(0.62))
                .frame(width: 14, height: 14)
                .background(Circle().fill(color))
                .overlay(Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
                .frame(width: 18, height: 18)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

struct WPPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 3.5)
            .background(Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.20 : 0.10)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5))
            .contentShape(Capsule())
    }
}

/// Behind-window vibrancy that stays "active" even though DockDock never is.
struct WPVibrancy: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// Hover tracking that works in a non-key panel of an inactive app (SwiftUI's onHover isn't reliable there).
struct WPHoverTracker: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> WPTrackingView {
        let v = WPTrackingView()
        v.onChange = onChange
        return v
    }
    func updateNSView(_ v: WPTrackingView, context: Context) { v.onChange = onChange }
}

final class WPTrackingView: NSView {
    var onChange: (@MainActor (Bool) -> Void)?
    private var area: NSTrackingArea?
    private var inside = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
        // Entering events aren't sent if the cursor is already inside when the area appears.
        if let w = window {
            let p = convert(w.mouseLocationOutsideOfEventStream, from: nil)
            set(visibleRect.contains(p))
        }
    }

    override func mouseEntered(with event: NSEvent) { set(true) }
    override func mouseExited(with event: NSEvent) { set(false) }

    private func set(_ value: Bool) {
        guard value != inside else { return }
        inside = value
        onChange?(value)
    }
}
