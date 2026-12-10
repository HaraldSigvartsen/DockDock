import AppKit
import ApplicationServices
import Combine
import SwiftUI

// Minimised Windows: the macOS Dock keeps minimised windows as tiles next to the Trash; DockDock keeps them in a widget.
// The tile shows how many windows are minimised (a badge, read when apps switch and when you open it) and a click lists
// them with their app icons: click one to bring it back, or Restore All. It needs Accessibility (it reads each app's
// windows); without it the popover says so. Nothing polls: the list is read when you open it and, at most every two
// seconds, when another app comes forward. Gallery previews read nothing.

struct MinimisedItem: Identifiable {
    let id: String
    let pid: pid_t
    let appName: String
    let window: WPWindow
}

/// The list as plain data so ordering can be self-tested: only minimised windows, grouped by app (A to Z), each app's
/// windows in the order the app reports them.
enum MinimisedList {
    static func build(_ apps: [(pid: pid_t, name: String, windows: [WPWindow])]) -> [MinimisedItem] {
        apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .flatMap { app in
                app.windows.filter(\.minimized).map {
                    MinimisedItem(id: "\(app.pid)-\($0.id)", pid: app.pid, appName: app.name, window: $0)
                }
            }
    }
}

final class MinimisedModel: ObservableObject {
    static let shared = MinimisedModel()
    @Published private(set) var items: [MinimisedItem] = []
    @Published private(set) var loading = false
    @Published private(set) var trusted = AXIsProcessTrusted()
    private var lastRead = Date.distantPast
    private var generation = 0

    private init() {}

    /// Reads every regular app's windows in the background. `minInterval` keeps app-switch refreshes cheap.
    func refresh(minInterval: TimeInterval = 0) {
        trusted = AXIsProcessTrusted()
        guard trusted else { items = []; return }
        guard Date().timeIntervalSince(lastRead) >= minInterval, !loading else { return }
        lastRead = Date()
        loading = true
        generation += 1
        let g = generation
        let me = getpid()
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != me
        }.map { ($0.processIdentifier, $0.localizedName ?? "App") }
        DispatchQueue.global(qos: .userInitiated).async {
            var found: [(pid: pid_t, name: String, windows: [WPWindow])] = []
            for (pid, name) in apps {
                if let list = WPWindowSource.axWindows(pid: pid), list.contains(where: \.minimized) { found.append((pid, name, list)) }
            }
            let items = MinimisedList.build(found)
            DispatchQueue.main.async {
                guard g == self.generation else { return }
                self.loading = false
                if items.map(\.id) != self.items.map(\.id) { self.items = items }
            }
        }
    }

    func restore(_ item: MinimisedItem) {
        WPWindowSource.focus(item.window, pid: item.pid)
        items.removeAll { $0.id == item.id }
    }

    func restoreAll() {
        let all = items
        items = []
        for i in all {
            if let ax = i.window.ax { AXUIElementSetAttributeValue(ax, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
        }
        if let last = all.last { WPWindowSource.focus(last.window, pid: last.pid) }
    }
}

struct MinimisedWidget: View {
    let ctx: WidgetContext

    var body: some View {
        if ctx.interactive { Live(ctx: ctx) } else { face(count: 2) }
    }

    fileprivate func face(count: Int) -> some View {
        let s = ctx.size
        return CWFace(ctx: ctx, symbol: "dock.arrow.down.rectangle", label: "Minimised")
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: s * 0.17, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(minWidth: s * 0.28, minHeight: s * 0.28)
                        .background(Circle().fill(ctx.accent))
                        .offset(x: s * 0.04, y: -s * 0.04)
                }
            }
    }

    private struct Live: View {
        let ctx: WidgetContext
        @ObservedObject var m = MinimisedModel.shared
        var body: some View {
            MinimisedWidget(ctx: ctx).face(count: m.items.count)
                .onTapGesture { m.refresh(); ctx.openPopover() }
                .onAppear { m.refresh(minInterval: 2) }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { _ in
                    m.refresh(minInterval: 2)
                }
                .help(m.items.isEmpty ? "No minimised windows" : "Bring back a minimised window")
        }
    }
}

struct MinimisedWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = MinimisedModel.shared
    var body: some View {
        Button("Restore All Minimised Windows") { m.refresh(); m.restoreAll() }
            .disabled(!m.trusted || m.items.isEmpty)
    }
}

struct MinimisedWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = MinimisedModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "dock.arrow.down.rectangle").foregroundStyle(ctx.accent)
                Text("Minimised").font(.headline)
                Spacer()
                if m.items.count > 1 {
                    Button("Restore All") { m.restoreAll(); ctx.closePopover() }.buttonStyle(.link).font(.system(size: 12))
                }
            }
            if !m.trusted {
                VStack(spacing: 6) {
                    Image(systemName: "hand.raised").font(.system(size: 26)).foregroundStyle(ctx.accent)
                    Text("Needs Accessibility").foregroundStyle(.secondary)
                    Text("To list other apps' windows, switch DockDock on under Privacy & Security ▸ Accessibility.")
                        .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                    Button("Allow…") { BadgeMonitor.shared.requestAccess() }.controlSize(.small)
                }
                .frame(maxWidth: .infinity, minHeight: 100)
            } else if m.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: m.loading ? "ellipsis" : "macwindow").font(.system(size: 26)).foregroundStyle(ctx.accent)
                    Text(m.loading ? "Looking…" : "No minimised windows").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 90)
            } else {
                ScrollView {
                    VStack(spacing: 2) { ForEach(m.items) { row($0) } }
                }
                .frame(maxHeight: 280)
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { m.refresh() }
    }

    private func row(_ i: MinimisedItem) -> some View {
        HStack(spacing: 9) {
            Image(nsImage: NSRunningApplication(processIdentifier: i.pid)?.icon ?? NSImage())
                .resizable().frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(i.window.title.isEmpty ? i.appName : i.window.title)
                    .font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text(i.appName).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { m.restore(i); ctx.closePopover() }
    }
}
