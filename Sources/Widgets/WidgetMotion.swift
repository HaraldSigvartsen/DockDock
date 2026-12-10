import AppKit
import SwiftUI

// A small motion kit for widgets (prefix WM). One rule decides whether anything moves, so every widget stays idle
// unless it has a reason to move:
//
//   - the dock must be showing (`\.dockVisible`; a hidden dock draws once),
//   - Reduce Motion must be off (System Settings ▸ Accessibility ▸ Display),
//   - a gallery or editor preview (`interactive == false`) only moves while the pointer is over it (`\.wmHovered`),
//   - "ambient" motion (weather, shimmer) plays while the tile is hovered and for a few seconds after the dock
//     comes out; it doesn't loop forever. Motion that is the point of the widget (equaliser while a track plays,
//     a graph that scrolls, a breathing exercise that was started) runs while the dock shows.
//
// Frame clocks (`WMLive`) are TimelineViews that exist only while animating, 10–24 fps, never a display-rate loop.
// Everything else is a one-shot SwiftUI animation (digit roll, ring sweep, spring pop), which costs nothing at rest.

// MARK: Environment

private struct WMHoveredKey: EnvironmentKey { static let defaultValue = false }
private struct WMInteractiveKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// The pointer is over this widget (the dock's tile, or a gallery preview).
    var wmHovered: Bool {
        get { self[WMHoveredKey.self] }
        set { self[WMHoveredKey.self] = newValue }
    }
    /// false in gallery and editor previews: sample data, nothing runs on its own.
    var wmInteractive: Bool {
        get { self[WMInteractiveKey.self] }
        set { self[WMInteractiveKey.self] = newValue }
    }
}

enum WMMotion {
    /// The system's Reduce Motion switch, read directly (for code that is not in a view).
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The one-shot animation widgets use for value changes; nil under Reduce Motion.
    static func ease(_ reduce: Bool, _ a: Animation = .smooth(duration: 0.45)) -> Animation? { reduce ? nil : a }

    /// Where a still frame is taken: far enough into the cycle that rain has fallen and bars have height.
    static let stillT: Double = 1.7

    /// Pure rule behind `WMLive` (and tested): does anything move right now?
    static func animating(interactive: Bool, dockVisible: Bool, hovered: Bool, reduceMotion: Bool,
                          ambient: Bool, burst: Bool) -> Bool {
        if reduceMotion { return false }
        if !interactive { return hovered }
        guard dockVisible else { return false }
        return ambient ? (hovered || burst) : true
    }
}

// MARK: Frame clock

/// The few seconds of ambient motion after a dock comes out. (A class: widgets are built without @State macros.)
final class WMBurst: ObservableObject {
    @Published var on = false
    private var work: DispatchWorkItem?

    func start(seconds: Double) {
        on = true
        work?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.on = false }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    func stop() {
        work?.cancel()
        if on { on = false }
    }
}

struct WMFrame {
    let date: Date
    /// Seconds on a steady clock, for sin() and phases. A still frame gets `WMMotion.stillT`.
    let t: Double
    let animating: Bool
}

/// A frame clock that runs only while `WMMotion.animating` says so. When it doesn't run, `content` is drawn once
/// (a still frame); with `idle` set and the widget live, it is redrawn every `idle` seconds (a clock's seconds).
struct WMLive<Content: View>: View {
    @Environment(\.dockVisible) private var dockVisible
    @Environment(\.wmHovered) private var hovered
    @Environment(\.wmInteractive) private var envInteractive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var burst = WMBurst()

    var interactive: Bool?
    var fps: Double = 20
    /// Plays while hovered and for `burstSeconds` after the dock comes out, instead of the whole time it shows.
    var ambient = false
    var burstSeconds: Double = 4
    /// Extra reason to move (a track is playing, an exercise is running); `ambient` is ignored while true.
    var active = true
    var idle: Double?
    let content: (WMFrame) -> Content

    init(interactive: Bool? = nil, fps: Double = 20, ambient: Bool = false, burstSeconds: Double = 4, active: Bool = true,
         idle: Double? = nil, @ViewBuilder content: @escaping (WMFrame) -> Content) {
        self.interactive = interactive
        self.fps = fps
        self.ambient = ambient
        self.burstSeconds = burstSeconds
        self.active = active
        self.idle = idle
        self.content = content
    }

    private var live: Bool { interactive ?? envInteractive }
    private var moving: Bool {
        guard active else { return false }
        return WMMotion.animating(interactive: live, dockVisible: dockVisible, hovered: hovered, reduceMotion: reduceMotion,
                                  ambient: ambient, burst: burst.on)
    }

    var body: some View {
        Group {
            if moving {
                TimelineView(.animation(minimumInterval: 1 / fps)) { tl in
                    content(WMFrame(date: tl.date, t: tl.date.timeIntervalSinceReferenceDate, animating: true))
                }
            } else if let idle, live, dockVisible {
                TimelineView(.periodic(from: .now, by: idle)) { tl in
                    content(WMFrame(date: tl.date, t: WMMotion.stillT, animating: false))
                }
            } else {
                content(WMFrame(date: Date(), t: WMMotion.stillT, animating: false))
            }
        }
        .onAppear { startBurst() }
        .onChange(of: dockVisible) { _, v in if v { startBurst() } }
        .onDisappear { burst.stop() }
    }

    private func startBurst() {
        guard ambient, live, dockVisible, !reduceMotion else { return }
        burst.start(seconds: burstSeconds)
    }
}

// MARK: Digit roll

/// Digits roll to their new value (macOS 14's numeric text transition). The string is what changes.
private struct WMRoll: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduce
    let value: String
    func body(content: Content) -> some View {
        content
            .contentTransition(reduce ? .identity : .numericText())
            .animation(reduce ? nil : .snappy(duration: 0.4), value: value)
    }
}

/// One-shot bump when `trigger` changes: scale up and spring back. Nothing runs at rest.
private struct WMPop<T: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduce
    let trigger: T
    let amount: CGFloat
    func body(content: Content) -> some View {
        if reduce {
            content
        } else {
            content.keyframeAnimator(initialValue: 1.0, trigger: trigger) { v, s in v.scaleEffect(s) } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(1 + amount, duration: 0.12)
                    SpringKeyframe(1.0, duration: 0.4, spring: .bouncy)
                }
            }
        }
    }
}

extension View {
    /// Digits of `value` roll when it changes (clocks, counters, percentages).
    func wmRoll(_ value: String) -> some View { modifier(WMRoll(value: value)) }
    /// A short spring bump whenever `trigger` changes (a tick, a state change).
    func wmPop<T: Equatable>(_ trigger: T, amount: CGFloat = 0.14) -> some View { modifier(WMPop(trigger: trigger, amount: amount)) }

    /// A soft highlight band crossing the view; `phase` 0…1 moves it left to right, nil hides it.
    func wmShimmer(phase: Double?, color: Color = .white, opacity: Double = 0.55) -> some View {
        overlay {
            if let phase {
                GeometryReader { g in
                    let band = g.size.width * 0.5
                    LinearGradient(colors: [color.opacity(0), color.opacity(opacity), color.opacity(0)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: band)
                        .offset(x: -band + (g.size.width + band) * CGFloat(phase))
                }
                .allowsHitTesting(false)
                .mask(self)
            }
        }
    }
}

// MARK: Ring

/// A progress ring that sweeps smoothly to its new value, with a soft glowing head.
struct WMRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    var fraction: Double
    var color: Color
    var lineWidth: CGFloat
    var track: Color = Color.primary.opacity(0.12)
    var glow = true
    /// false: jump to the new value (the seconds ring at the minute, where a reverse sweep would look wrong).
    var animates = true

    var body: some View {
        let f = min(1, max(0, fraction))
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.0005, f))
                .stroke(AngularGradient(colors: [color.opacity(0.55), color], center: .center,
                                        startAngle: .degrees(0), endAngle: .degrees(max(1, 360 * f))),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: glow ? color.opacity(0.35) : .clear, radius: lineWidth * 0.5)
        }
        .animation(reduce || !animates ? nil : .smooth(duration: 0.6), value: f)
    }
}

// MARK: Series and sparkline

/// A fixed-length history of samples that a sparkline scrolls across. Reference type: the owner pushes samples
/// and bumps its own published counter, the sparkline reads it.
final class WMSeries {
    private(set) var values: [Double]
    private(set) var lastPush = Date()
    let capacity: Int
    let interval: TimeInterval

    init(capacity: Int = 40, interval: TimeInterval = 2, seed: [Double] = []) {
        self.capacity = capacity
        self.interval = interval
        values = Array(seed.suffix(capacity))
    }

    func push(_ v: Double, at date: Date = Date()) {
        values.append(max(0, v))
        if values.count > capacity { values.removeFirst(values.count - capacity) }
        lastPush = date
    }

    func clear() { values = [] }

    /// The values as 0…1 against `peak` (at least `floor`, so a quiet line doesn't fill the whole graph).
    func normalized(peak: Double? = nil, floor: Double = 0) -> [Double] {
        let top = max(floor, peak ?? values.max() ?? 0, 0.000001)
        return values.map { min(1, $0 / top) }
    }

    /// How far the next sample is on its way (0 just after a push, 1 one interval later).
    func progress(at date: Date) -> Double { min(1, max(0, date.timeIntervalSince(lastPush) / interval)) }

    /// A made-up wave for gallery previews.
    static func sample(count: Int = 40, base: Double = 0.4, swing: Double = 0.3, seed: Double = 0) -> [Double] {
        (0..<count).map { i in
            let x = Double(i) + seed
            return min(1, max(0.02, base + swing * sin(x * 0.45) * 0.6 + swing * 0.4 * sin(x * 1.3 + 1)))
        }
    }
}

/// Line and soft fill over a 0…1 series. `scroll` (0…1) glides the picture left between two samples.
struct WMSparkline: View {
    var values: [Double]
    var scroll: Double = 1
    var color: Color
    var capacity = 40
    var line: CGFloat = 1.4
    var fill = true

    var body: some View {
        Canvas { c, size in
            guard values.count > 1 else { return }
            let n = values.count
            let dx = size.width / CGFloat(max(1, capacity - 1))
            func pt(_ i: Int) -> CGPoint {
                let x = size.width - CGFloat(n - 1 - i) * dx - (1 - CGFloat(scroll)) * dx
                return CGPoint(x: x, y: size.height * (1 - CGFloat(values[i])) * 0.92 + size.height * 0.04)
            }
            var path = Path()
            path.move(to: pt(0))
            for i in 1..<n {
                // gentle curve through the points
                let a = pt(i - 1), b = pt(i)
                let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                path.addQuadCurve(to: mid, control: a)
                if i == n - 1 { path.addQuadCurve(to: b, control: mid) }
            }
            let last = pt(n - 1)
            var area = path
            area.addLine(to: CGPoint(x: min(size.width, last.x), y: size.height))
            area.addLine(to: CGPoint(x: pt(0).x, y: size.height))
            area.closeSubpath()
            c.clipToLayer { l in l.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black)) }
            if fill {
                c.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.35), color.opacity(0.02)]),
                                                   startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            c.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
            c.fill(Path(ellipseIn: CGRect(x: min(size.width, last.x) - 2, y: last.y - 2, width: 4, height: 4)), with: .color(color))
        }
    }
}

// MARK: Equaliser

/// Bars that dance while `playing` and sit as dots when not.
struct WMEqualizer: View {
    var playing: Bool
    var t: Double
    var color: Color
    var bars = 4

    var body: some View {
        Canvas { c, size in
            let gap = size.width * 0.14
            let w = (size.width - gap * CGFloat(bars - 1)) / CGFloat(bars)
            for i in 0..<bars {
                let k = Double(i)
                let wave = abs(sin(t * (2.4 + 0.8 * k) + k * 1.7)) * (0.65 + 0.35 * sin(t * 1.3 + k * 2.1))
                let f = playing ? 0.18 + 0.82 * wave : 0.08
                let h = max(w, size.height * CGFloat(f))
                let r = CGRect(x: CGFloat(i) * (w + gap), y: size.height - h, width: w, height: h)
                c.fill(Path(roundedRect: r, cornerRadius: w / 2), with: .color(color))
            }
        }
    }
}

// MARK: Weather art

enum WMWeatherKind: Equatable {
    case clear, partly, cloudy, fog, drizzle, rain, heavyRain, snow, thunder

    /// WMO weather codes as Open-Meteo reports them.
    static func from(code: Int) -> WMWeatherKind {
        switch code {
        case 0: return .clear
        case 1, 2: return .partly
        case 3: return .cloudy
        case 45, 48: return .fog
        case 51...57: return .drizzle
        case 61...65, 66, 67: return .rain
        case 80, 81: return .rain
        case 82: return .heavyRain
        case 71...77, 85, 86: return .snow
        case 95...99: return .thunder
        default: return .cloudy
        }
    }

    var words: String {
        switch self {
        case .clear: return "Clear"
        case .partly: return "Partly cloudy"
        case .cloudy: return "Cloudy"
        case .fog: return "Fog"
        case .drizzle: return "Drizzle"
        case .rain: return "Rain"
        case .heavyRain: return "Heavy rain"
        case .snow: return "Snow"
        case .thunder: return "Thunderstorm"
        }
    }
}

/// The weather as a small animated picture: rays turn, clouds drift, rain and snow fall, lightning flashes.
/// Drawn with Canvas from the frame's time `t`; a still frame (reduce motion, previews) is a good picture too.
struct WMWeatherIcon: View {
    var kind: WMWeatherKind
    var isDay = true
    var t: Double
    var animating = true

    var body: some View {
        Canvas { c, size in
            let s = min(size.width, size.height)
            let r = CGRect(x: (size.width - s) / 2, y: (size.height - s) / 2, width: s, height: s)
            Self.draw(&c, in: r, kind: kind, isDay: isDay, t: t, animating: animating)
        }
    }

    static func draw(_ c: inout GraphicsContext, in r: CGRect, kind: WMWeatherKind, isDay: Bool, t: Double, animating: Bool) {
        let s = r.width
        switch kind {
        case .clear:
            celestial(&c, center: CGPoint(x: r.midX, y: r.midY), radius: s * 0.24, isDay: isDay, t: t)
        case .partly:
            celestial(&c, center: CGPoint(x: r.minX + s * 0.38, y: r.minY + s * 0.36), radius: s * 0.19, isDay: isDay, t: t)
            cloud(&c, CGRect(x: r.minX + s * 0.18, y: r.minY + s * 0.36, width: s * 0.74, height: s * 0.5),
                  tone: 1, dx: sin(t * 0.6) * s * 0.025)
        case .cloudy:
            cloud(&c, CGRect(x: r.minX + s * 0.04, y: r.minY + s * 0.22, width: s * 0.6, height: s * 0.42), tone: 0.8, dx: -sin(t * 0.5) * s * 0.025)
            cloud(&c, CGRect(x: r.minX + s * 0.24, y: r.minY + s * 0.38, width: s * 0.72, height: s * 0.5), tone: 1, dx: sin(t * 0.6) * s * 0.025)
        case .fog:
            cloud(&c, CGRect(x: r.minX + s * 0.14, y: r.minY + s * 0.12, width: s * 0.72, height: s * 0.46), tone: 0.85, dx: 0)
            for i in 0..<3 {
                let y = r.minY + s * (0.66 + 0.1 * CGFloat(i))
                let off = sin(t * 0.7 + Double(i) * 1.6) * s * 0.06
                let w = s * (0.7 - 0.1 * CGFloat(i))
                c.fill(Path(roundedRect: CGRect(x: r.midX - w / 2 + off, y: y, width: w, height: s * 0.05), cornerRadius: s * 0.025),
                       with: .color(Color.gray.opacity(0.7)))
            }
        case .drizzle, .rain, .heavyRain:
            let tone: Double = kind == .drizzle ? 0.9 : 0.7
            cloud(&c, CGRect(x: r.minX + s * 0.1, y: r.minY + s * 0.1, width: s * 0.8, height: s * 0.5), tone: tone, dx: sin(t * 0.5) * s * 0.02)
            let n = kind == .heavyRain ? 7 : (kind == .rain ? 5 : 3)
            for i in 0..<n {
                let seed = Double(i) * 0.371
                let phase = animating ? (t * (kind == .drizzle ? 0.7 : 1.1) + seed).truncatingRemainder(dividingBy: 1) : (seed * 2.1).truncatingRemainder(dividingBy: 1)
                let x = r.minX + s * (0.24 + 0.52 * CGFloat(i) / CGFloat(max(1, n - 1)))
                let y0 = r.minY + s * 0.58 + CGFloat(phase) * s * 0.34
                var p = Path()
                p.move(to: CGPoint(x: x, y: y0))
                p.addLine(to: CGPoint(x: x - s * 0.03, y: y0 + s * (kind == .drizzle ? 0.06 : 0.1)))
                c.stroke(p, with: .color(Color(red: 0.35, green: 0.65, blue: 1).opacity(1 - phase * 0.7)),
                         style: StrokeStyle(lineWidth: max(1, s * 0.035), lineCap: .round))
            }
        case .snow:
            cloud(&c, CGRect(x: r.minX + s * 0.1, y: r.minY + s * 0.1, width: s * 0.8, height: s * 0.5), tone: 0.85, dx: sin(t * 0.5) * s * 0.02)
            for i in 0..<6 {
                let seed = Double(i) * 0.287
                let phase = animating ? (t * 0.35 + seed).truncatingRemainder(dividingBy: 1) : (seed * 3.3).truncatingRemainder(dividingBy: 1)
                let x = r.minX + s * (0.22 + 0.56 * CGFloat(i) / 5) + CGFloat(sin(t * 1.6 + Double(i))) * s * 0.03
                let y = r.minY + s * 0.62 + CGFloat(phase) * s * 0.3
                let d = s * 0.055
                c.fill(Path(ellipseIn: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)), with: .color(.white.opacity(1 - phase * 0.6)))
            }
        case .thunder:
            cloud(&c, CGRect(x: r.minX + s * 0.1, y: r.minY + s * 0.08, width: s * 0.8, height: s * 0.5), tone: 0.5, dx: sin(t * 0.5) * s * 0.02)
            let f = (t / 3.1).truncatingRemainder(dividingBy: 1)
            let flash = !animating || f < 0.09 || (f > 0.15 && f < 0.21)
            var bolt = Path()
            let x = r.minX + s * 0.5, y = r.minY + s * 0.5
            bolt.move(to: CGPoint(x: x + s * 0.06, y: y))
            bolt.addLine(to: CGPoint(x: x - s * 0.1, y: y + s * 0.22))
            bolt.addLine(to: CGPoint(x: x - s * 0.01, y: y + s * 0.22))
            bolt.addLine(to: CGPoint(x: x - s * 0.07, y: y + s * 0.42))
            bolt.addLine(to: CGPoint(x: x + s * 0.13, y: y + s * 0.16))
            bolt.addLine(to: CGPoint(x: x + s * 0.03, y: y + s * 0.16))
            bolt.closeSubpath()
            c.fill(bolt, with: .color(Color.yellow.opacity(flash ? 1 : 0.25)))
        }
    }

    /// Sun with turning rays, or a crescent moon with twinkling stars at night.
    private static func celestial(_ c: inout GraphicsContext, center: CGPoint, radius: CGFloat, isDay: Bool, t: Double) {
        if isDay {
            let spin = t * 0.35
            for i in 0..<10 {
                let a = spin + Double(i) / 10 * 2 * .pi
                let pulse = 1 + 0.12 * sin(t * 1.8 + Double(i))
                var p = Path()
                p.move(to: CGPoint(x: center.x + cos(a) * radius * 1.35, y: center.y + sin(a) * radius * 1.35))
                p.addLine(to: CGPoint(x: center.x + cos(a) * radius * (1.35 + 0.42 * pulse), y: center.y + sin(a) * radius * (1.35 + 0.42 * pulse)))
                c.stroke(p, with: .color(Color(red: 1, green: 0.78, blue: 0.2)), style: StrokeStyle(lineWidth: max(1, radius * 0.17), lineCap: .round))
            }
            let disc = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            c.fill(disc, with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.35), Color(red: 1, green: 0.62, blue: 0.1)]),
                                               center: CGPoint(x: center.x - radius * 0.3, y: center.y - radius * 0.3),
                                               startRadius: 0, endRadius: radius * 1.4))
        } else {
            c.drawLayer { l in
                l.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                       with: .color(Color(red: 0.96, green: 0.93, blue: 0.78)))
                l.blendMode = .destinationOut
                l.fill(Path(ellipseIn: CGRect(x: center.x - radius * 0.35, y: center.y - radius * 1.1, width: radius * 1.7, height: radius * 1.7)),
                       with: .color(.black))
            }
            for i in 0..<3 {
                let a = 0.6 + Double(i) * 2.1
                let x = center.x + cos(a) * radius * 1.5, y = center.y - abs(sin(a)) * radius * 1.4
                let o = 0.5 + 0.5 * sin(t * 2 + Double(i) * 1.9)
                let d = radius * 0.16
                c.fill(Path(ellipseIn: CGRect(x: x - d, y: y - d, width: d * 2, height: d * 2)), with: .color(.white.opacity(0.35 + 0.65 * o)))
            }
        }
    }

    private static func cloud(_ c: inout GraphicsContext, _ r: CGRect, tone: Double, dx: CGFloat) {
        let x = r.minX + dx, y = r.minY, w = r.width, h = r.height
        var p = Path()
        p.addRoundedRect(in: CGRect(x: x, y: y + h * 0.42, width: w, height: h * 0.58), cornerSize: CGSize(width: h * 0.29, height: h * 0.29))
        p.addEllipse(in: CGRect(x: x + w * 0.12, y: y + h * 0.18, width: h * 0.6, height: h * 0.6))
        p.addEllipse(in: CGRect(x: x + w * 0.36, y: y, width: h * 0.78, height: h * 0.78))
        let top = Color(white: 0.5 + 0.5 * tone), bottom = Color(white: 0.36 + 0.54 * tone)
        c.fill(p, with: .linearGradient(Gradient(colors: [top, bottom]), startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x, y: y + h)))
    }
}

// MARK: Second hand

/// A second hand that ticks like a quartz movement: a quick step with a little overshoot, once a second.
/// `angle` must grow with time (see `angle(at:)`), so the spring always turns forwards.
struct WMSecondHand: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    var date: Date
    var length: CGFloat
    var width: CGFloat
    var color: Color
    var springs: Bool

    /// Degrees, from the whole seconds since the start of the UTC day. (A day has 86 400 s, so the number stays small
    /// enough for the renderer's float precision; the one backwards step at 00:00 UTC is drawn without animation.)
    static func angle(at date: Date) -> Double {
        Double(Int(date.timeIntervalSince1970) % 86_400) * 6
    }

    var body: some View {
        let a = Self.angle(at: date)
        let wrapped = a < 6
        ZStack {
            Capsule().fill(color).frame(width: width, height: length * 1.16).offset(y: -length * 0.42)
        }
        .frame(width: length * 2, height: length * 2)
        .rotationEffect(.degrees(a))
        .animation(reduce || !springs || wrapped ? nil : .interpolatingSpring(stiffness: 260, damping: 11), value: a)
    }
}

// MARK: Battery

/// A drawn battery: outline, nub, a fill that glides to `level` (0…100) and, while charging, a bolt and a shimmer band.
struct WMBatteryGlyph: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    var level: Int
    var charging: Bool
    var low: Bool
    /// 0…1 position of the shimmer band; nil for none.
    var shimmer: Double?

    var body: some View {
        GeometryReader { g in
            let h = g.size.height, w = g.size.width - h * 0.14
            let corner = h * 0.3
            let fraction = CGFloat(min(100, max(0, level))) / 100
            let color: Color = charging ? .green : (low ? .red : Color.primary.opacity(0.85))
            HStack(spacing: h * 0.04) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(Color.primary.opacity(0.45), lineWidth: max(1, h * 0.07))
                    RoundedRectangle(cornerRadius: corner * 0.6, style: .continuous)
                        .fill(color.gradient)
                        .frame(width: max(h * 0.2, (w - h * 0.2) * fraction), height: h - h * 0.2)
                        .padding(h * 0.1)
                        .wmShimmer(phase: shimmer, opacity: 0.6)
                        .animation(reduce ? nil : .smooth(duration: 0.8), value: level)
                    if charging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: h * 0.55, weight: .bold))
                            .foregroundStyle(.white, .white)
                            .shadow(color: .black.opacity(0.5), radius: 1)
                            .frame(maxWidth: .infinity)
                            .wmPop(charging)
                    }
                }
                .frame(width: w, height: h)
                Capsule().fill(Color.primary.opacity(0.45)).frame(width: h * 0.1, height: h * 0.34)
            }
        }
    }
}
