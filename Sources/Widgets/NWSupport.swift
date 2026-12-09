import AppKit
import SwiftUI

// Shared helpers for the widgets in NewWidgets*.swift (prefix NW). Same rules as the older widget files: state lives in
// ObservableObject singletons, nothing is started (timers, processes, observers) unless `ctx.interactive`, and tools
// are run with `Process` + argument arrays, never a shell string.

enum NW {
    /// Number with the app locale ("1.2", "234").
    static func number(_ v: Double, decimals: Int = 1) -> String {
        let f = NumberFormatter()
        f.locale = appLocale
        f.numberStyle = .decimal
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = decimals
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }

    /// Decimal units like Finder: "512 MB", "234 GB", "1.2 TB".
    static func bytes(_ b: Int64) -> String {
        let v = Double(max(0, b))
        let units = ["B", "kB", "MB", "GB", "TB"]
        var x = v, i = 0
        while x >= 999.5 && i < units.count - 1 { x /= 1000; i += 1 }
        return number(x, decimals: i >= 3 && x < 9.95 ? 1 : 0) + " " + units[i]
    }

    static func percent(_ f: Double) -> String { "\(Int((min(1, max(0, f)) * 100).rounded())) %" }

    /// Green until `warn`, orange until `bad`, red above (fractions of 1).
    static func load(_ f: Double, warn: Double = 0.7, bad: Double = 0.9, base: Color) -> Color {
        f >= bad ? .red : (f >= warn ? .orange : base)
    }

    /// Runs a tool directly on a background queue; the completion runs on the main queue with exit status and trimmed stdout.
    static func run(_ tool: String, _ args: [String], completion: ((Int32, String) -> Void)? = nil) {
        DispatchQueue.global(qos: .userInitiated).async {
            let r = mwRunProcess(tool, args)
            if let completion {
                let text = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
                DispatchQueue.main.async { completion(r.status, text) }
            }
        }
    }

    static func openURL(_ s: String) { if let u = URL(string: s) { NSWorkspace.shared.open(u) } }

    static func openApp(_ path: String) {
        guard FileManager.default.fileExists(atPath: path) else { return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: cfg)
    }

    static func copy(_ s: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
    }

    /// "3 min ago", "yesterday", "2 d ago" without pulling in a formatter that follows the system locale.
    static func ago(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        if s < 60 { return "just now" }
        if s < 3600 { return "\(s / 60) min ago" }
        if s < 86400 { return "\(s / 3600) h ago" }
        return "\(s / 86400) d ago"
    }
}

/// Reference-counted start/stop so a shared sampler only runs while an interactive widget is on screen.
final class NWSampler {
    private var users = 0
    private var timer: Timer?
    private let interval: TimeInterval
    private let tick: () -> Void
    private let onStop: () -> Void

    init(interval: TimeInterval, tick: @escaping () -> Void, onStop: @escaping () -> Void = {}) {
        self.interval = interval
        self.tick = tick
        self.onStop = onStop
    }

    var isRunning: Bool { timer != nil }

    func acquire() {
        users += 1
        guard users == 1 else { return }
        tick()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func release() {
        guard users > 0 else { return }
        users -= 1
        guard users == 0 else { return }
        timer?.invalidate()
        timer = nil
        onStop()
    }
}

extension View {
    /// Standard tile: horizontal padding and the themed tile background.
    func nwTile(_ ctx: WidgetContext, width: CGFloat = 1) -> some View {
        padding(.horizontal, ctx.size * 0.08)
            .tile(width: ctx.size * width, height: ctx.size, enabled: ctx.tiles)
    }

    /// Standard popover frame.
    func nwPopover(width: CGFloat = 280) -> some View {
        padding(14).frame(width: width)
    }

    /// Runs `start` when the widget shows up and `stop` when it goes away; neither runs in gallery previews.
    func nwLifecycle(_ ctx: WidgetContext, start: @escaping () -> Void, stop: @escaping () -> Void) -> some View {
        onAppear { if ctx.interactive { start() } }
            .onDisappear { if ctx.interactive { stop() } }
    }
}

/// Thin progress bar.
func nwBar(_ fraction: Double, color: Color, height: CGFloat = 5) -> some View {
    GeometryReader { geo in
        ZStack(alignment: .leading) {
            Capsule().fill(Color.primary.opacity(0.12))
            Capsule().fill(color).frame(width: max(height, geo.size.width * CGFloat(min(1, max(0, fraction)))))
        }
    }
    .frame(height: height)
}

/// Caption on top, big value below: the layout most tiles share.
func nwValueTile(_ ctx: WidgetContext, symbol: String, caption: String, value: String, detail: String? = nil,
                 valueColor: Color? = nil) -> some View {
    let s = ctx.size
    return VStack(spacing: s * 0.03) {
        HStack(spacing: s * 0.05) {
            Image(systemName: symbol).font(.system(size: s * 0.13, weight: .bold)).foregroundStyle(ctx.accent)
            mwCaption(caption, size: s)
        }
        Text(value)
            .font(.system(size: s * 0.27, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(valueColor ?? Color.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
        if let detail {
            Text(detail)
                .font(.system(size: s * 0.13, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

/// "label ........ value" row for popovers.
func nwRow(_ label: String, _ value: String, color: Color? = nil) -> some View {
    HStack {
        Text(label).foregroundStyle(.secondary)
        Spacer(minLength: 8)
        Text(value).monospacedDigit().foregroundStyle(color ?? Color.primary).lineLimit(1).minimumScaleFactor(0.7)
    }
    .font(.system(size: 12))
}

func nwPopoverHeader(_ title: String, symbol: String, refresh: (() -> Void)? = nil) -> some View {
    HStack {
        Image(systemName: symbol).foregroundStyle(.secondary)
        Text(title).font(.headline)
        Spacer()
        if let refresh {
            Button(action: refresh) { Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold)) }
                .buttonStyle(.plain)
                .help("Refresh")
        }
    }
}

/// Plain button in a popover, with a symbol.
func nwAction(_ title: String, symbol: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 18)
            Text(title)
            Spacer()
        }
        .font(.system(size: 12))
        .padding(.horizontal, 8).padding(.vertical, 6)
        .mwRow()
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
}
