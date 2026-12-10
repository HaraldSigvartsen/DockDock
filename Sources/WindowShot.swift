import AppKit
import SwiftUI

// Snapshots of DockDock's own windows for checking design (`--snapshot-settings`, `--snapshot-gallery`).
//
// ImageRenderer can't draw AppKit controls (switches, pickers, sliders, text fields): it paints grey, disabled-looking
// placeholders with "prohibited" glyphs, which makes every page look washed out. So these tools put the view in a
// real window, bring it on screen, let it lay out and draw, and capture that window with `screencapture -l`. That
// synthesises no mouse or keyboard events. If the capture fails (screen locked, no Screen Recording permission for the
// parent process), the window's own contents are drawn with `cacheDisplay`, which keeps the controls but not blur.

/// Keeps the size it was given even when taller than the screen (a whole page in one image).
private final class ShotWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    // Drawn as the active window even when macOS won't hand a command-line process the focus: inactive windows get
    // grey sidebars, grey switches and grey title buttons.
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

enum WindowShot {
    @MainActor static func capture<V: View>(_ root: V, size: CGSize, dark: Bool, to path: String) {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        NSApp.appearance = appearance
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let w = ShotWindow(contentRect: NSRect(x: screen.visibleFrame.minX + 40,
                                               y: screen.visibleFrame.maxY - size.height - 20,
                                               width: size.width, height: size.height),
                           styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.appearance = appearance
        let host = NSHostingController(rootView: root.environment(\.controlActiveState, .key))
        host.sizingOptions = []
        w.contentViewController = host
        w.setContentSize(size)
        w.setFrameOrigin(NSPoint(x: screen.visibleFrame.minX + 40, y: screen.visibleFrame.maxY - w.frame.height - 20))
        NSApp.setActivationPolicy(.regular)   // an accessory app can't be the active one
        NSApp.activate(ignoringOtherApps: true)
        NSRunningApplication.current.activate(options: [.activateIgnoringOtherApps, .activateAllWindows])
        w.makeKeyAndOrderFront(nil)
        spin(1.0)
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification] { NotificationCenter.default.post(name: n, object: w) }
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        spin(0.8)
        if !NSApp.isActive { print("snapshot: the app could not become active (screen locked?): switches and the sidebar are drawn as for an inactive window") }
        let out = URL(fileURLWithPath: path)
        try? FileManager.default.removeItem(at: out)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l", String(w.windowNumber), path]
        try? p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 || !FileManager.default.fileExists(atPath: path) || fileIsBlank(out) {
            print("snapshot: screencapture failed, drawing the window contents instead (no blur)")
            if let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: out)
            }
        }
        w.close()
    }

    private static func spin(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(mode: .default, before: end) }
    }

    private static func fileIsBlank(_ url: URL) -> Bool {
        ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) < 2000
    }
}
