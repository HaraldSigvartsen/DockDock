import AppKit
import SwiftUI

// MARK: - Model

/// What Music or Spotify is playing, read with AppleScript (MediaRemote is closed to third-party apps
/// on macOS 15.4+). Polls only while an enabled dock shows a "Now Playing" widget, and only talks to
/// players that are already running – the scripts never launch them.
final class NowPlayingModel: ObservableObject {
    static let shared = NowPlayingModel()

    enum Player: String {
        case music, spotify
        var bundleID: String { self == .music ? "com.apple.Music" : "com.spotify.client" }
        var title: String { self == .music ? "Music" : "Spotify" }
        var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }
    }

    struct Track: Equatable {
        var title: String
        var artist: String
        var playing: Bool
        var player: Player
        var artworkURL: String?
        var key: String { "\(player.rawValue)|\(title)|\(artist)" }
    }

    @Published private(set) var track: Track?
    @Published private(set) var artwork: NSImage?
    /// A running player DockDock isn't allowed to ask yet (or was refused by the user): the tile says "Allow…"
    /// instead of "Nothing playing", and the system prompt only ever appears from a click on it.
    struct Blocked: Equatable { var player: Player; var denied: Bool }
    @Published private(set) var blocked: Blocked?
    private var timer: PresenceTimer?   // only while a dock is showing; hidden docks have nobody to tell
    private var inFlight = false
    private var artworkKey: String?
    /// Scripting runs off the main thread so a slow player never stalls the dock animation.
    private let queue = DispatchQueue(label: "app.dockdock.nowplaying")
    private static var compiled: [String: NSAppleScript] = [:]   // only touched on `queue`
    private static let sep = "\u{1F}"

    private init() {
        timer = PresenceTimer(interval: 1.5) { [weak self] in self?.poll() }
        DispatchQueue.main.async { self.poll() }
    }

    /// True when some enabled dock currently shows a Now Playing widget.
    private var widgetPresent: Bool {
        let store = Store.shared
        return store.config.docks.contains { d in
            d.enabled && store.profile(forDock: d.id).items.contains { $0.widget == .nowPlaying }
        }
    }

    func poll() {
        // Snapshot and self-test runs never script other apps (no Automation prompts from tests).
        guard !AppDelegate.isToolRun, widgetPresent, !inFlight else { return }
        let running = [Player.spotify, .music].filter(\.isRunning)
        guard !running.isEmpty else { if blocked != nil { blocked = nil }; apply(nil); return }
        inFlight = true
        queue.async {
            // Asking macOS first (without the prompt) keeps the first AppleEvent from popping up a permission dialog
            // nobody asked for: only a click on the tile does that.
            var found: [Track] = []
            var block: Blocked?
            for p in running {
                switch AutomationAccess.state(bundleID: p.bundleID) {
                case .granted: if let t = Self.read(p) { found.append(t) }
                case .undetermined: if block == nil { block = Blocked(player: p, denied: false) }
                case .denied: if block == nil { block = Blocked(player: p, denied: true) }
                case .notRunning: break
                }
            }
            let best = found.first(where: \.playing) ?? found.first
            DispatchQueue.main.async {
                self.inFlight = false
                let b = best == nil ? block : nil
                if self.blocked != b { self.blocked = b }
                self.apply(best)
            }
        }
    }

    /// The click on an "Allow…" tile: shows the system prompt (first time) or opens Automation settings (after a no).
    func allow() {
        guard let b = blocked else { return }
        if b.denied {
            if let u = URL(string: AutomationAccess.privacyURL) { NSWorkspace.shared.open(u) }
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        queue.async {
            _ = AutomationAccess.state(bundleID: b.player.bundleID, askIfNeeded: true)   // blocks until answered
            DispatchQueue.main.async { self.poll() }
        }
    }

    private func apply(_ t: Track?) {
        if t != track { track = t }
        let key = t?.key
        guard key != artworkKey else { return }
        artworkKey = key
        artwork = nil
        guard let t else { return }
        if let s = t.artworkURL, let url = URL(string: s), url.scheme == "https" {
            WidgetNet.session.dataTask(with: url) { data, _, _ in
                guard let data, let img = NSImage(data: data) else { return }
                DispatchQueue.main.async { if self.artworkKey == key { self.artwork = img } }
            }.resume()
        } else if t.player == .music {
            queue.async {
                let src = """
                if application id "com.apple.Music" is running then
                    tell application id "com.apple.Music" to return raw data of artwork 1 of current track
                end if
                """
                guard let data = Self.run(src)?.data, let img = NSImage(data: data) else { return }
                DispatchQueue.main.async { if self.artworkKey == key { self.artwork = img } }
            }
        }
    }

    /// A made-up track for README images (`--snapshot-readme`); polling is off in tool runs.
    func showSample(title: String, artist: String) {
        track = Track(title: title, artist: artist, playing: true, player: .music)
    }

    /// "playpause", "next track" or "previous track", sent to the player that is showing.
    func send(_ command: String) {
        guard let p = track?.player ?? [Player.spotify, .music].first(where: \.isRunning), p.isRunning else { return }
        if command == "playpause", var t = track { t.playing.toggle(); track = t }   // feels instant
        queue.async {
            _ = Self.run("with timeout of 3 seconds\nif application id \"\(p.bundleID)\" is running then tell application id \"\(p.bundleID)\" to \(command)\nend timeout")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.poll() }
        }
    }

    /// Brings the player to the front; opens Music when nothing is running (only on a click).
    func openPlayer() {
        let p = track?.player ?? [Player.spotify, .music].first(where: \.isRunning) ?? .music
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleID).first {
            app.activate()
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: p.bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    // MARK: Scripting (runs on `queue`)

    private static func read(_ p: Player) -> Track? {
        let extra = p == .spotify ? " & sep & (artwork url of trk)" : ""
        // `with timeout`: a player that is busy or hung gives up after 3 s instead of the 2-minute default, which
        // would hold up this queue (and every play/pause click queued behind it).
        let src = """
        with timeout of 3 seconds
            if application id "\(p.bundleID)" is running then
                set sep to character id 31
                tell application id "\(p.bundleID)"
                    set playerState to player state as string
                    if playerState is "stopped" then return ""
                    set trk to current track
                    return playerState & sep & (name of trk) & sep & (artist of trk)\(extra)
                end tell
            end if
            return ""
        end timeout
        """
        guard let r = run(src)?.stringValue, !r.isEmpty else { return nil }
        let parts = r.components(separatedBy: sep)
        guard parts.count >= 3, !parts[1].isEmpty else { return nil }
        return Track(title: parts[1], artist: parts[2], playing: parts[0] == "playing", player: p,
                     artworkURL: parts.count > 3 && !parts[3].isEmpty ? parts[3] : nil)
    }

    private static func run(_ src: String) -> NSAppleEventDescriptor? {
        var err: NSDictionary?
        let script: NSAppleScript
        if let s = compiled[src] {
            script = s
        } else {
            guard let s = NSAppleScript(source: src), s.compileAndReturnError(&err) else { return nil }
            compiled[src] = s
            script = s
        }
        let r = script.executeAndReturnError(&err)
        return err == nil ? r : nil
    }
}

// MARK: - Widget

struct NowPlayingWidget: View {
    let size: CGFloat
    let tiles: Bool
    let accent: Color
    let interactive: Bool
    @ObservedObject var model = NowPlayingModel.shared

    var body: some View {
        // Gallery previews show a sample instead of live data.
        let t = interactive ? model.track
            : NowPlayingModel.Track(title: "Now Playing", artist: "Music and Spotify", playing: true, player: .music)
        let blocked = interactive && t == nil ? model.blocked : nil
        HStack(spacing: size * 0.14) {
            artwork(t)
                .frame(width: size * 0.74, height: size * 0.74)
                .contentShape(Rectangle())
                .onTapGesture { if blocked != nil { model.allow() } else { model.openPlayer() } }
            VStack(alignment: .leading, spacing: size * 0.02) {
                Text(t?.title ?? (blocked.map { "Allow \($0.player.title)…" } ?? "Nothing playing"))
                    .font(.system(size: size * 0.2, weight: .semibold))
                    .minimumScaleFactor(0.8)
                Text(t.map { $0.artist.isEmpty ? $0.player.title : $0.artist }
                     ?? (blocked.map { $0.denied ? "Turn on in Settings" : "Click to show what's playing" } ?? "Music or Spotify"))
                    .font(.system(size: size * 0.16))
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(.secondary)
                if let t {
                    HStack(spacing: size * 0.12) {
                        control("backward.fill") { model.send("previous track") }
                        control(t.playing ? "pause.fill" : "play.fill", big: true) { model.send("playpause") }
                        control("forward.fill") { model.send("next track") }
                    }
                    .padding(.top, size * 0.02)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let t {
                // Equaliser bars dance while a track plays (WidgetMotion.swift); dots when paused.
                WMLive(interactive: interactive, fps: 15, active: t.playing) { f in
                    WMEqualizer(playing: t.playing, t: f.t, color: accent, bars: 4)
                }
                .frame(width: size * 0.2, height: size * 0.28)
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, size * 0.13)
        .tile(width: size * WidgetKind.nowPlaying.widthFactor, height: size, enabled: tiles)
        .onTapGesture { if blocked != nil { model.allow() } }
        .help(t.map { "\($0.title) – \($0.artist) (\($0.player.title))" }
              ?? (blocked.map { $0.denied ? "DockDock isn't allowed to control \($0.player.title). Click to open System Settings." : "Click to allow DockDock to read what \($0.player.title) is playing." } ?? "Nothing playing"))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Now Playing")
        .accessibilityValue(t.map { "\($0.title), \($0.artist), \($0.playing ? "playing" : "paused")" }
                            ?? (blocked.map { $0.denied ? "\($0.player.title) access is off" : "Allow access to \($0.player.title)" } ?? "Nothing playing"))
    }

    @ViewBuilder private func artwork(_ t: NowPlayingModel.Track?) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.14, style: .continuous)
        if interactive, let img = model.artwork {
            Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                .clipShape(shape)
                .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
        } else {
            shape.fill(LinearGradient(colors: [accent, accent.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Image(systemName: t == nil ? "music.note" : "music.note.list")
                    .font(.system(size: size * 0.3, weight: .semibold))
                    .foregroundStyle(.white))
                .opacity(t == nil ? 0.55 : 1)
        }
    }

    private func control(_ symbol: String, big: Bool = false, action: @escaping () -> Void) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size * (big ? 0.22 : 0.17), weight: .semibold))
            .frame(width: size * 0.26, height: size * 0.24)
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
    }
}
