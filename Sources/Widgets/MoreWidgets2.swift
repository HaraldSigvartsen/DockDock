import AppKit
import SwiftUI

// More widgets, part 2: Bluetooth batteries, Crypto ticker, Shortcuts.
// Helpers (`mwRunProcess`, `mwCaption`, `mwRow`, ...) come from MoreWidgets.swift.

// MARK: - 7. Bluetooth batteries

struct MWBTLevel: Equatable {
    let label: String      // "", "Left", "Right", "Case"
    let percent: Int
}

struct MWBTDevice: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let symbol: String
    let levels: [MWBTLevel]

    /// The level that matters for the tile: the lowest of the device itself (the case doesn't count).
    var lowest: Int? { levels.filter { $0.label != "Case" }.map(\.percent).min() ?? levels.map(\.percent).min() }
}

enum MWBluetooth {
    static func symbol(name: String, type: String?) -> String {
        let n = name.lowercased(), t = (type ?? "").lowercased()
        if n.contains("airpods") || n.contains("beats") { return n.contains("max") ? "headphones" : "airpods" }
        if n.contains("trackpad") || t.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if n.contains("mouse") || t.contains("mouse") { return "computermouse" }
        if n.contains("keyboard") || t.contains("keyboard") { return "keyboard" }
        if t.contains("head") { return "headphones" }
        if t.contains("gamepad") || t.contains("game") || n.contains("controller") { return "gamecontroller" }
        return "wave.3.right"
    }

    private static func percent(_ any: Any?) -> Int? {
        if let n = any as? Int { return (0...100).contains(n) ? n : nil }
        guard let s = any as? String else { return nil }
        let digits = s.filter(\.isNumber)
        guard let n = Int(digits), (0...100).contains(n) else { return nil }
        return n
    }

    /// Connected devices with battery info from `system_profiler SPBluetoothDataType -json`.
    static func parseProfiler(_ data: Data) -> [MWBTDevice] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let top = (root["SPBluetoothDataType"] as? [[String: Any]])?.first,
              let connected = top["device_connected"] as? [[String: Any]] else { return [] }
        var out: [MWBTDevice] = []
        for entry in connected {
            for (name, value) in entry {
                guard let props = value as? [String: Any] else { continue }
                var levels: [MWBTLevel] = []
                if let p = percent(props["device_batteryLevelMain"]) ?? percent(props["device_batteryLevel"]) {
                    levels.append(MWBTLevel(label: "", percent: p))
                }
                if let p = percent(props["device_batteryLevelLeft"]) { levels.append(MWBTLevel(label: "Left", percent: p)) }
                if let p = percent(props["device_batteryLevelRight"]) { levels.append(MWBTLevel(label: "Right", percent: p)) }
                if let p = percent(props["device_batteryLevelCase"]) { levels.append(MWBTLevel(label: "Case", percent: p)) }
                guard !levels.isEmpty else { continue }
                out.append(MWBTDevice(name: name, symbol: symbol(name: name, type: props["device_minorType"] as? String),
                                      levels: levels))
            }
        }
        return out
    }

    /// Devices from `ioreg -r -k BatteryPercent` output (Apple Magic Mouse / Keyboard / Trackpad and other HID devices).
    static func parseIOReg(_ text: String) -> [MWBTDevice] {
        var out: [MWBTDevice] = []
        var product: String?
        func value(_ line: Substring, key: String) -> String? {
            guard let r = line.range(of: "\"\(key)\" = ") else { return nil }
            return String(line[r.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        }
        for line in text.split(separator: "\n") {
            if line.contains("+-o ") { product = nil }
            if let p = value(line, key: "Product"), !p.isEmpty { product = p }
            if let b = value(line, key: "BatteryPercent"), let n = Int(b), (0...100).contains(n), let name = product {
                out.append(MWBTDevice(name: name, symbol: symbol(name: name, type: nil), levels: [MWBTLevel(label: "", percent: n)]))
                product = nil
            }
        }
        return out
    }

    /// Profiler results win (they know AirPods' parts); ioreg fills in devices it doesn't list.
    static func merge(_ primary: [MWBTDevice], _ extra: [MWBTDevice]) -> [MWBTDevice] {
        var all = primary
        for d in extra where !all.contains(where: { $0.name.lowercased() == d.name.lowercased() }) { all.append(d) }
        return all.sorted { ($0.lowest ?? 101) < ($1.lowest ?? 101) }
    }

    static func fetch() -> [MWBTDevice] {
        let sp = mwRunProcess("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"])
        let io = mwRunProcess("/usr/sbin/ioreg", ["-r", "-k", "BatteryPercent", "-l", "-w0"])
        return merge(sp.status == 0 ? parseProfiler(Data(sp.out.utf8)) : [], io.status == 0 ? parseIOReg(io.out) : [])
    }

    static func color(_ percent: Int) -> Color {
        percent <= 15 ? .red : (percent <= 30 ? .orange : .green)
    }
}

final class MWBluetoothModel: ObservableObject {
    static let shared = MWBluetoothModel()
    @Published private(set) var devices: [MWBTDevice] = []
    @Published private(set) var loaded = false
    @Published private(set) var refreshing = false
    private var watchers: Set<UUID> = []
    private var timer: Timer?

    static let sample: [MWBTDevice] = [
        MWBTDevice(name: "Magic Mouse", symbol: "computermouse", levels: [MWBTLevel(label: "", percent: 18)]),
        MWBTDevice(name: "AirPods Pro", symbol: "airpods", levels: [MWBTLevel(label: "Left", percent: 64), MWBTLevel(label: "Right", percent: 70), MWBTLevel(label: "Case", percent: 85)]),
        MWBTDevice(name: "Magic Keyboard", symbol: "keyboard", levels: [MWBTLevel(label: "", percent: 82)]),
    ]

    func watch(_ id: UUID) {
        watchers.insert(id)
        if timer == nil {
            let t = Timer(timeInterval: 300, repeats: true) { [weak self] _ in self?.refresh() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        if !loaded { refresh() }
    }

    func unwatch(_ id: UUID) {
        watchers.remove(id)
        if watchers.isEmpty { timer?.invalidate(); timer = nil }
    }

    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        DispatchQueue.global(qos: .utility).async {
            let found = MWBluetooth.fetch()
            DispatchQueue.main.async {
                self.devices = found
                self.loaded = true
                self.refreshing = false
            }
        }
    }
}

struct BluetoothBatteriesWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = MWBluetoothModel.shared

    var body: some View {
        let s = ctx.size
        let devices = ctx.interactive ? m.devices : MWBluetoothModel.sample
        let worst = devices.first { $0.lowest != nil }
        VStack(spacing: s * 0.03) {
            if let d = worst, let p = d.lowest {
                Image(systemName: d.symbol).font(.system(size: s * 0.2, weight: .medium)).foregroundStyle(.secondary)
                Text("\(p)%")
                    .font(.system(size: s * 0.28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(p <= 30 ? MWBluetooth.color(p) : Color.primary)
                Text(d.name)
                    .font(.system(size: s * 0.13, weight: .medium))
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "wave.3.right").font(.system(size: s * 0.26, weight: .medium)).foregroundStyle(.secondary)
                Text(m.loaded || !ctx.interactive ? "None" : "…")
                    .font(.system(size: s * 0.17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, s * 0.08)
        .tile(width: s * 1.2, height: s, enabled: ctx.tiles)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .onAppear { if ctx.interactive { m.watch(ctx.item.id) } }
        .onDisappear { if ctx.interactive { m.unwatch(ctx.item.id) } }
        .help(devices.isEmpty ? "No Bluetooth devices with a battery connected" : devices.compactMap { d in d.lowest.map { "\(d.name): \($0)%" } }.joined(separator: "\n"))
    }
}

struct BluetoothBatteriesWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Show Devices…") { ctx.openPopover() }
        Button("Refresh") { MWBluetoothModel.shared.refresh() }
        Button("Open Bluetooth Settings") {
            if let u = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") { NSWorkspace.shared.open(u) }
        }
    }
}

struct BluetoothBatteriesWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = MWBluetoothModel.shared

    var body: some View {
        let devices = ctx.interactive ? m.devices : MWBluetoothModel.sample
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Bluetooth Batteries").font(.headline)
                Spacer()
                if ctx.interactive && m.refreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Button { if ctx.interactive { m.refresh() } } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .help("Refresh")
                }
            }
            if devices.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "wave.3.right").font(.system(size: 26)).foregroundStyle(.secondary)
                    Text(m.loaded ? "No devices connected" : "Looking for devices…").foregroundStyle(.secondary)
                    if m.loaded {
                        Text("Connected mice, keyboards, trackpads and AirPods show up here.")
                            .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 90)
            } else {
                VStack(spacing: 4) {
                    ForEach(devices) { d in row(d) }
                }
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { if ctx.interactive { m.refresh() } }
    }

    private func row(_ d: MWBTDevice) -> some View {
        HStack(spacing: 10) {
            Image(systemName: d.symbol).font(.system(size: 16)).frame(width: 22).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 5) {
                Text(d.name).font(.system(size: 13)).lineLimit(1)
                ForEach(d.levels.indices, id: \.self) { i in
                    let l = d.levels[i]
                    HStack(spacing: 6) {
                        if !l.label.isEmpty {
                            Text(l.label).font(.system(size: 10)).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.12))
                                Capsule().fill(MWBluetooth.color(l.percent))
                                    .frame(width: max(geo.size.height, geo.size.width * CGFloat(l.percent) / 100))
                            }
                        }
                        .frame(height: 5)
                        Text("\(l.percent)%").font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit()
                            .frame(width: 36, alignment: .trailing)
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .mwRow()
    }
}

// MARK: - 8. Crypto ticker

enum MWCrypto {
    static let coins: [(title: String, id: String, symbol: String)] = [
        ("Bitcoin (BTC)", "bitcoin", "BTC"), ("Ethereum (ETH)", "ethereum", "ETH"), ("Solana (SOL)", "solana", "SOL"),
    ]
    static let currencies: [(code: String, sign: String)] = [("usd", "$"), ("eur", "€"), ("nok", "kr")]

    static func coin(_ ctx: WidgetContext) -> String { sanitize(ctx.config["coin"] ?? "") ?? "bitcoin" }
    static func currency(_ ctx: WidgetContext) -> String {
        let c = (ctx.config["currency"] ?? "usd").lowercased()
        return currencies.contains { $0.code == c } ? c : "usd"
    }

    /// CoinGecko ids are lowercase letters, digits and dashes.
    static func sanitize(_ raw: String) -> String? {
        let s = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "-")
        guard !s.isEmpty, s.count <= 64, s.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return nil }
        return s
    }

    static func symbol(_ id: String) -> String {
        coins.first { $0.id == id }?.symbol ?? String(id.prefix(5)).uppercased()
    }

    static func sign(_ cur: String) -> String { currencies.first { $0.code == cur }?.sign ?? cur.uppercased() }

    static func formatPrice(_ v: Double, currency: String) -> String {
        let sign = self.sign(currency)
        let body: String
        let f = NumberFormatter()
        f.locale = appLocale
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        if v >= 1_000_000 {
            body = String(format: "%.2f", v / 1_000_000) + "M"
        } else if v >= 1000 {
            f.maximumFractionDigits = 0
            body = f.string(from: NSNumber(value: v)) ?? String(Int(v))
        } else if v >= 1 {
            f.minimumFractionDigits = 2; f.maximumFractionDigits = 2
            body = f.string(from: NSNumber(value: v)) ?? String(v)
        } else {
            f.minimumFractionDigits = 2; f.maximumFractionDigits = 6
            body = f.string(from: NSNumber(value: v)) ?? String(v)
        }
        return currency == "nok" ? "\(body) \(sign)" : "\(sign)\(body)"
    }

    /// Parses CoinGecko `simple/price` output for the requested (coin, currency) pairs.
    static func parse(_ data: Data, pairs: [(coin: String, cur: String)]) -> [String: (price: Double, change: Double?)] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: [String: Any]] else { return [:] }
        var out: [String: (Double, Double?)] = [:]
        for (coin, cur) in pairs {
            guard let entry = root[coin], let price = (entry[cur] as? NSNumber)?.doubleValue else { continue }
            out["\(coin)|\(cur)"] = (price, (entry["\(cur)_24h_change"] as? NSNumber)?.doubleValue)
        }
        return out
    }
}

final class MWCryptoModel: ObservableObject {
    static let shared = MWCryptoModel()

    struct Quote {
        var price: Double
        var change24h: Double?
        /// The last different price seen before `price` (for "change since last value").
        var previous: Double?
        var fetched: Date

        /// Percent change since the previous distinct value; falls back to the 24 h change.
        var change: (percent: Double, isSinceLast: Bool)? {
            if let p = previous, p > 0 { return ((price - p) / p * 100, true) }
            return change24h.map { ($0, false) }
        }
    }

    @Published private(set) var quotes: [String: Quote] = [:]
    @Published private(set) var offline: Set<String> = []
    private var watchers: [UUID: String] = [:]
    private var timer: Timer?
    private var inFlight = false

    static let sample = Quote(price: 97_412, change24h: 1.2, previous: 97_050, fetched: Date())

    static func key(_ coin: String, _ cur: String) -> String { "\(coin)|\(cur)" }

    func watch(_ id: UUID, coin: String, cur: String) {
        watchers[id] = Self.key(coin, cur)
        if timer == nil {
            let t = Timer(timeInterval: 120, repeats: true) { [weak self] _ in self?.refresh() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        let k = Self.key(coin, cur)
        if quotes[k].map({ Date().timeIntervalSince($0.fetched) > 60 }) ?? true { refresh() }
    }

    func unwatch(_ id: UUID) {
        watchers[id] = nil
        if watchers.isEmpty { timer?.invalidate(); timer = nil }
    }

    private static func download(_ req: URLRequest, pairs: [(coin: String, cur: String)]) async -> [String: (price: Double, change: Double?)] {
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if (resp as? HTTPURLResponse)?.statusCode == 200 { return MWCrypto.parse(data, pairs: pairs) }
        } catch {}
        return [:]
    }

    func refresh() {
        guard !inFlight, !watchers.isEmpty else { return }
        let keys = Set(watchers.values)
        let pairs = keys.compactMap { k -> (coin: String, cur: String)? in
            let p = k.split(separator: "|").map(String.init)
            return p.count == 2 ? (p[0], p[1]) : nil
        }
        guard !pairs.isEmpty else { return }
        inFlight = true
        var c = URLComponents(string: "https://api.coingecko.com/api/v3/simple/price")!
        c.queryItems = [
            .init(name: "ids", value: Set(pairs.map(\.coin)).sorted().joined(separator: ",")),
            .init(name: "vs_currencies", value: Set(pairs.map(\.cur)).sorted().joined(separator: ",")),
            .init(name: "include_24hr_change", value: "true"),
        ]
        var req = URLRequest(url: c.url!, timeoutInterval: 15)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        Task {
            let parsed = await Self.download(req, pairs: pairs)
            await MainActor.run {
                self.inFlight = false
                for k in keys {
                    if let r = parsed[k] {
                        var q = self.quotes[k] ?? Quote(price: r.price, change24h: r.change, previous: nil, fetched: Date())
                        if abs(q.price - r.price) > 1e-12 { q.previous = q.price; q.price = r.price }
                        q.change24h = r.change
                        q.fetched = Date()
                        self.quotes[k] = q
                        self.offline.remove(k)
                    } else {
                        self.offline.insert(k)
                    }
                }
            }
        }
    }
}

struct CryptoTickerWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = MWCryptoModel.shared

    var body: some View {
        let s = ctx.size
        let coin = MWCrypto.coin(ctx), cur = MWCrypto.currency(ctx)
        let key = MWCryptoModel.key(coin, cur)
        let q: MWCryptoModel.Quote? = ctx.interactive ? m.quotes[key] : MWCryptoModel.sample
        let offline = ctx.interactive && m.offline.contains(key)
        let symbol = ctx.interactive ? MWCrypto.symbol(coin) : "BTC"
        let change = q?.change
        VStack(spacing: s * 0.035) {
            HStack(spacing: s * 0.05) {
                Image(systemName: offline ? "wifi.slash" : "bitcoinsign.circle.fill")
                    .font(.system(size: s * 0.14, weight: .semibold))
                    .foregroundStyle(offline ? Color.orange : ctx.accent)
                mwCaption(symbol, size: s)
            }
            Text(q.map { MWCrypto.formatPrice($0.price, currency: cur) } ?? "–")
                .font(.system(size: s * 0.27, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .opacity(offline ? 0.55 : 1)
            if let c = change, !offline {
                HStack(spacing: s * 0.02) {
                    Image(systemName: c.percent >= 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                        .font(.system(size: s * 0.09))
                    Text(String(format: "%.2f%%", abs(c.percent)))
                        .font(.system(size: s * 0.15, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    if !c.isSinceLast {
                        Text("24h").font(.system(size: s * 0.11, weight: .medium)).foregroundStyle(.secondary)
                    }
                }
                .foregroundStyle(c.percent >= 0 ? Color.green : Color.red)
            } else {
                Text(offline ? "Offline" : (ctx.interactive ? "Loading…" : " "))
                    .font(.system(size: s * 0.14, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, s * 0.08)
        .tile(width: s * 1.4, height: s, enabled: ctx.tiles)
        .onTapGesture {
            guard ctx.interactive else { return }
            if let u = URL(string: "https://www.coingecko.com/en/coins/\(coin)") { NSWorkspace.shared.open(u) }
        }
        .onAppear { if ctx.interactive { m.watch(ctx.item.id, coin: coin, cur: cur) } }
        .onChange(of: key) { _, _ in if ctx.interactive { m.watch(ctx.item.id, coin: coin, cur: cur) } }
        .onDisappear { if ctx.interactive { m.unwatch(ctx.item.id) } }
        .help(helpText(coin: coin, cur: cur, q: q, offline: offline))
    }

    private func helpText(coin: String, cur: String, q: MWCryptoModel.Quote?, offline: Bool) -> String {
        guard let q else { return offline ? "\(coin): offline" : "\(coin): loading" }
        var t = "\(coin) in \(cur.uppercased()): " + MWCrypto.formatPrice(q.price, currency: cur)
        if let c = q.change24h { t += String(format: "\n24 h: %+.2f%%", c) }
        if let p = q.previous { t += "\nPrevious: " + MWCrypto.formatPrice(p, currency: cur) }
        if offline { t += "\nOffline – showing the last value" }
        return t + "\nClick to open CoinGecko"
    }
}

struct CryptoTickerWidgetMenu: View {
    let ctx: WidgetContext

    var body: some View {
        let coin = MWCrypto.coin(ctx), cur = MWCrypto.currency(ctx)
        Menu("Coin") {
            ForEach(MWCrypto.coins, id: \.id) { c in
                Button {
                    ctx.setConfig("coin", c.id)
                } label: {
                    if c.id == coin { Label(c.title, systemImage: "checkmark") } else { Text(c.title) }
                }
            }
            Divider()
            Button("Custom…") {
                DispatchQueue.main.async {
                    var value = MWCrypto.coins.contains { $0.id == coin } ? "" : coin
                    var message = "CoinGecko coin id, e.g. dogecoin, cardano or ripple."
                    while true {
                        guard let input = promptText("Custom Coin", message: message, value: value) else { return }
                        if let id = MWCrypto.sanitize(input) { ctx.setConfig("coin", id); return }
                        value = input
                        message = "Couldn't use “\(input)”. Use letters, digits and dashes, e.g. bitcoin-cash."
                    }
                }
            }
        }
        Menu("Currency") {
            ForEach(MWCrypto.currencies, id: \.code) { c in
                Button {
                    ctx.setConfig("currency", c.code)
                } label: {
                    if c.code == cur { Label(c.code.uppercased(), systemImage: "checkmark") } else { Text(c.code.uppercased()) }
                }
            }
        }
        Button("Refresh") { MWCryptoModel.shared.refresh() }
    }
}

// MARK: - 9. Shortcuts

enum MWShortcuts {
    /// `shortcuts list` prints one name per line.
    static func parseList(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static let sample = ["Morning Routine", "Resize Image", "Send ETA", "Start Focus", "Text Last Image", "Toggle Dark Mode"]
}

final class MWShortcutsModel: ObservableObject {
    static let shared = MWShortcutsModel()
    enum Outcome { case ok, failed }
    @Published private(set) var names: [String] = []
    @Published private(set) var loaded = false
    @Published private(set) var loading = false
    @Published private(set) var running: Set<String> = []
    @Published private(set) var outcome: [String: Outcome] = [:]
    @Published var filter: [UUID: String] = [:]

    func load(force: Bool = false) {
        guard !loading, force || !loaded else { return }
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let r = mwRunProcess("/usr/bin/shortcuts", ["list"])
            let list = r.status == 0 ? MWShortcuts.parseList(r.out) : []
            DispatchQueue.main.async {
                self.names = list
                self.loaded = true
                self.loading = false
            }
        }
    }

    func run(_ name: String) {
        guard !running.contains(name) else { return }
        running.insert(name)
        outcome[name] = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let r = mwRunProcess("/usr/bin/shortcuts", ["run", name])
            DispatchQueue.main.async {
                self.running.remove(name)
                self.outcome[name] = r.status == 0 ? .ok : .failed
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { self.outcome[name] = nil }
            }
        }
    }
}

struct ShortcutsWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = MWShortcutsModel.shared

    private var pinned: String? {
        let p = ctx.config["pinned"] ?? ""
        return p.isEmpty ? nil : p
    }

    var body: some View {
        let s = ctx.size
        let name = ctx.interactive ? pinned : "Morning Routine"
        let running = name.map { m.running.contains($0) } ?? false
        let outcome = name.flatMap { m.outcome[$0] }
        VStack(spacing: s * 0.04) {
            ZStack {
                if running {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: outcome == .ok ? "checkmark" : (outcome == .failed ? "exclamationmark.triangle.fill" : "bolt.fill"))
                        .font(.system(size: s * (name == nil ? 0.36 : 0.3), weight: .semibold))
                        .foregroundStyle(outcome == .failed ? Color.orange : (outcome == .ok ? Color.green : ctx.accent))
                }
            }
            .frame(height: s * 0.36)
            if let name {
                Text(name)
                    .font(.system(size: s * 0.14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, s * 0.06)
            }
        }
        .tile(width: s, height: s, enabled: ctx.tiles)
        .onTapGesture {
            guard ctx.interactive else { return }
            if let name { m.run(name) } else { ctx.openPopover() }
        }
        .help(name.map { "Run “\($0)”" } ?? "Choose a shortcut")
    }
}

struct ShortcutsWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = MWShortcutsModel.shared

    var body: some View {
        let pinned = ctx.config["pinned"] ?? ""
        if !pinned.isEmpty {
            Button("Run “\(pinned)”") { m.run(pinned) }
        }
        Button("Choose Shortcut…") { ctx.openPopover() }
        if !pinned.isEmpty {
            Button("Unpin Shortcut") { ctx.setConfig("pinned", nil) }
        }
        Button("Open Shortcuts") { openApp("/System/Applications/Shortcuts.app") }
    }
}

struct ShortcutsWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = MWShortcutsModel.shared
    /// The popover's ctx is a snapshot; keep the pin choice here so the star updates immediately.
    @ObservedObject var pins = MWShortcutsPins.shared

    var body: some View {
        let id = ctx.item.id
        let all = ctx.interactive ? m.names : MWShortcuts.sample
        let query = (m.filter[id] ?? "").trimmingCharacters(in: .whitespaces)
        let names = query.isEmpty ? all : all.filter { $0.localizedCaseInsensitiveContains(query) }
        let pinned = pins.value(ctx)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Shortcuts").font(.headline)
                Spacer()
                if ctx.interactive && m.loading {
                    ProgressView().controlSize(.small)
                } else {
                    Button { if ctx.interactive { m.load(force: true) } } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .help("Reload")
                }
            }
            if all.count > 6 {
                TextField("Filter…", text: Binding(get: { m.filter[id] ?? "" }, set: { m.filter[id] = $0 }))
                    .textFieldStyle(.roundedBorder)
            }
            if all.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "bolt.slash").font(.system(size: 26)).foregroundStyle(.secondary)
                    Text(m.loaded ? "No shortcuts found" : "Loading shortcuts…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 80)
            } else if names.isEmpty {
                Text("No matches").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 50)
            } else if names.count <= 8 {
                VStack(spacing: 4) { rows(names, pinned: pinned) }
            } else {
                ScrollView { VStack(spacing: 4) { rows(names, pinned: pinned) } }.frame(height: 300)
            }
            Text(pinned.map { "Tile runs “\($0)”" } ?? "Pin a shortcut to run it with one click on the tile")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { if ctx.interactive { m.load() } }
        .onDisappear { m.filter[id] = nil; pins.forget(id) }
    }

    @ViewBuilder private func rows(_ names: [String], pinned: String?) -> some View {
        ForEach(names, id: \.self) { n in row(n, pinned: pinned) }
    }

    private func row(_ name: String, pinned: String?) -> some View {
        let isPinned = pinned == name
        let running = m.running.contains(name)
        let outcome = m.outcome[name]
        return HStack(spacing: 8) {
            Button {
                guard ctx.interactive else { return }
                m.run(name)
            } label: {
                HStack(spacing: 8) {
                    ZStack {
                        if running {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: outcome == .ok ? "checkmark.circle.fill" : (outcome == .failed ? "exclamationmark.triangle.fill" : "play.fill"))
                                .font(.system(size: outcome == nil ? 10 : 13))
                                .foregroundStyle(outcome == .ok ? Color.green : (outcome == .failed ? Color.orange : ctx.accent))
                        }
                    }
                    .frame(width: 16)
                    Text(name).font(.system(size: 13)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Run")
            Button {
                guard ctx.interactive else { return }
                pins.set(isPinned ? nil : name, ctx)
            } label: {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11))
                    .foregroundStyle(isPinned ? ctx.accent : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(isPinned ? "Unpin from Tile" : "Pin to Tile")
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .mwRow(highlight: isPinned)
    }
}

/// Pin choice with an in-memory mirror, because a popover's `ctx.config` doesn't refresh while it is open.
final class MWShortcutsPins: ObservableObject {
    static let shared = MWShortcutsPins()
    @Published private var local: [UUID: String?] = [:]

    func value(_ ctx: WidgetContext) -> String? {
        if !ctx.interactive { return "Morning Routine" }
        if let v = local[ctx.item.id] { return v }
        let p = ctx.config["pinned"] ?? ""
        return p.isEmpty ? nil : p
    }

    func forget(_ id: UUID) { local[id] = nil }

    func set(_ name: String?, _ ctx: WidgetContext) {
        local[ctx.item.id] = .some(name)
        ctx.setConfig("pinned", name)
    }
}
