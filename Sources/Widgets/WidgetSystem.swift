import AppKit
import SwiftUI

// Shared plumbing for the widgets (audit, Dec 2026): clock-change events, a deadline ticker that sleeps while the dock
// is hidden, a bounded network session, a persistent geocoding cache, and the TCC (Automation) check used by Now Playing.

// MARK: - Clock changes

/// Posts a new `epoch` whenever the wall clock, the time zone, the day or the locale changes, and when the Mac wakes.
/// `VisibleTimeline` restarts on every epoch, so a clock never keeps showing yesterday's zone or a stale minute after
/// sleep, a time-zone change, a manual clock change or midnight.
final class ClockEvents: ObservableObject {
    static let shared = ClockEvents()
    @Published private(set) var epoch = 0
    private var pending = false

    private init() {
        let nc = NotificationCenter.default
        for name in [Notification.Name.NSSystemTimeZoneDidChange, .NSSystemClockDidChange, .NSCalendarDayChanged,
                     NSLocale.currentLocaleDidChangeNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                // The cached `TimeZone.current` only follows the system after this call.
                if n.name == .NSSystemTimeZoneDidChange { NSTimeZone.resetSystemTimeZone() }
                self?.bump()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.bump()
        }
    }

    /// Coalesces bursts (a time-zone change posts several notifications) into one redraw.
    func bump() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.pending = false
            self?.epoch += 1
        }
    }
}

// MARK: - Ticker that sleeps with the dock

/// Ticks every `interval` while a dock is showing; while every dock is hidden it only wakes once, at `deadline()`, so a
/// running timer still rings but nothing redraws or wakes the Mac in between. Stops itself when `deadline()` is nil.
final class DeadlineTicker {
    private let interval: TimeInterval
    private let deadline: () -> Date?
    private let tick: () -> Void
    private var timer: Timer?
    private var token: NSObjectProtocol?

    init(interval: TimeInterval, deadline: @escaping () -> Date?, tick: @escaping () -> Void) {
        self.interval = interval
        self.deadline = deadline
        self.tick = tick
        token = NotificationCenter.default.addObserver(forName: DockPresence.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.reschedule()
            self?.tick()
        }
        reschedule()
    }

    deinit { stop() }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let t = token { NotificationCenter.default.removeObserver(t) }
        token = nil
    }

    /// Call after the deadline moved (a timer started, paused or finished).
    func reschedule() {
        timer?.invalidate()
        timer = nil
        guard token != nil, let end = deadline() else { return }
        let t: Timer
        if DockPresence.anyVisible {
            t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        } else {
            t = Timer(fire: max(end, Date().addingTimeInterval(0.05)), interval: 0, repeats: false) { [weak self] _ in
                self?.tick()
                self?.reschedule()
            }
        }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}

// MARK: - Network

/// The one URLSession the widgets use for their (few) online calls: no cookies or disk cache, a short timeout, and no
/// waiting for connectivity, so a missing network is an error within seconds instead of a minute-long hang.
enum WidgetNet {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 8
        c.timeoutIntervalForResource = 15
        c.waitsForConnectivity = false
        c.httpCookieStorage = nil
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    /// Why a lookup failed: nothing wrong with the request (offline, timeout, server) versus a city that doesn't exist.
    enum Failure: Error { case offline, notFound }
}

/// City → coordinates (and time zone) from Open-Meteo's geocoder, remembered across launches so Weather and Sun Times
/// ask once per city instead of once per launch.
struct GeoPlace: Codable, Equatable {
    var name: String
    var lat: Double
    var lon: Double
    var timezone: String?
}

enum GeoCache {
    private static let key = "widgets.geocache.v1"
    private static var memory: [String: GeoPlace] = {
        guard let data = UserDefaults.standard.data(forKey: key),
              let m = try? JSONDecoder().decode([String: GeoPlace].self, from: data) else { return [:] }
        return m
    }()

    static func normalise(_ city: String) -> String {
        city.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func cached(_ city: String) -> GeoPlace? { memory[normalise(city)] }

    static func store(_ place: GeoPlace, for city: String) {
        memory[normalise(city)] = place
        // Bounded: a handful of cities, never a growing file.
        if memory.count > 40 { memory = Dictionary(uniqueKeysWithValues: Array(memory.prefix(20))) }
        if let data = try? JSONEncoder().encode(memory) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// Cached place, else one geocoding request (8 s timeout). Throws `.notFound` only when the service answered
    /// and knows no such city; every other failure is `.offline`.
    static func locate(_ city: String) async throws -> GeoPlace {
        if let c = cached(city) { return c }
        let q = city.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, q.count <= 80 else { throw WidgetNet.Failure.notFound }
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: q), .init(name: "count", value: "1"), .init(name: "language", value: "en")]
        let data: Data
        do {
            let (d, resp) = try await WidgetNet.session.data(from: c.url!)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw WidgetNet.Failure.offline }
            data = d
        } catch { throw WidgetNet.Failure.offline }
        guard let place = parse(data) else { throw WidgetNet.Failure.notFound }
        await MainActor.run { store(place, for: city) }
        return place
    }

    /// First result of an Open-Meteo geocoding answer (nil when the service found nothing or the body isn't one).
    static func parse(_ data: Data) -> GeoPlace? {
        struct G: Decodable {
            struct P: Decodable { let name: String; let latitude: Double; let longitude: Double; let timezone: String? }
            let results: [P]?
        }
        guard let p = (try? JSONDecoder().decode(G.self, from: data))?.results?.first,
              (-90...90).contains(p.latitude), (-180...180).contains(p.longitude) else { return nil }
        return GeoPlace(name: p.name, lat: p.latitude, lon: p.longitude, timezone: p.timezone)
    }
}

// MARK: - Automation (AppleEvents) permission

/// What macOS says about DockDock controlling another app, without ever showing the prompt: the widget shows an
/// "Allow…" state and only the user's click asks.
enum AutomationAccess {
    enum State { case granted, denied, undetermined, notRunning }

    /// `askIfNeeded` shows the system prompt and blocks until it is answered: call from a background queue and only
    /// from a click.
    static func state(bundleID: String, askIfNeeded: Bool = false) -> State {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else { return .notRunning }
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return .undetermined }
        let status = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, askIfNeeded)
        switch Int(status) {
        case 0: return .granted
        case -1744: return .undetermined   // errAEEventWouldRequireUserConsent
        case -1743: return .denied         // errAEEventNotPermitted
        default: return .undetermined
        }
    }

    static let privacyURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
}

// MARK: - Spoken values (VoiceOver)

enum WidgetSpeech {
    static func time(_ d: Date) -> String { mwFormatter("HH:mm").string(from: d) }
    static func date(_ d: Date) -> String { mwFormatter("EEEE d MMMM").string(from: d) }
    static func longDate(_ d: Date) -> String { mwFormatter("EEEE d MMMM yyyy").string(from: d) }
}
