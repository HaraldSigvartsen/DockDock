import AppKit
import CoreWLAN
import Darwin
import IOKit
import SwiftUI

// New widgets, part 2 (network and Mac info, no permissions): Wi-Fi, VPN, Local IP, Top Processes, About This Mac,
// Time Machine, Sleep & Screen Saver. Nothing here talks to the internet.

// MARK: - 6. Wi-Fi

struct NWWifiInfo: Equatable {
    var powered = true
    var ssid: String?
    var rssi = 0          // dBm, 0 when not associated
    var rate = 0.0        // Mbit/s
    var channel: Int?

    var connected: Bool { powered && rssi != 0 }
    /// 0...4 bars from the signal strength.
    var bars: Int { NWWifi.bars(rssi: rssi) }
}

enum NWWifi {
    static func bars(rssi: Int) -> Int {
        if rssi == 0 { return 0 }
        if rssi >= -55 { return 4 }
        if rssi >= -65 { return 3 }
        if rssi >= -75 { return 2 }
        if rssi >= -85 { return 1 }
        return 0
    }

    static func quality(_ rssi: Int) -> String {
        switch bars(rssi: rssi) {
        case 4: return "Excellent"
        case 3: return "Good"
        case 2: return "Fair"
        default: return "Weak"
        }
    }

    /// The network name, or why there isn't one: macOS hides it from apps without Location Services.
    static func name(_ i: NWWifiInfo) -> String {
        if !i.powered { return "Wi-Fi off" }
        if !i.connected { return "Not connected" }
        return i.ssid ?? "Wi-Fi"
    }

    static func read() -> NWWifiInfo? {
        guard let w = CWWiFiClient.shared().interface() else { return nil }
        var i = NWWifiInfo()
        i.powered = w.powerOn()
        i.ssid = w.ssid()
        i.rssi = w.rssiValue()
        i.rate = w.transmitRate()
        i.channel = w.wlanChannel()?.channelNumber
        return i
    }
}

final class NWWifiModel: ObservableObject {
    static let shared = NWWifiModel()
    @Published private(set) var info: NWWifiInfo?
    @Published private(set) var loaded = false
    private lazy var sampler = NWSampler(interval: 10, tick: { [weak self] in self?.refresh() })
    private init() {}
    func acquire() { sampler.acquire() }
    func release() { sampler.release() }
    func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let i = NWWifi.read()
            DispatchQueue.main.async { self.info = i; self.loaded = true }
        }
    }
    func setPower(_ on: Bool) {
        DispatchQueue.global(qos: .userInitiated).async {
            try? CWWiFiClient.shared().interface()?.setPower(on)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.refresh() }
        }
    }
    static let sample = NWWifiInfo(powered: true, ssid: "Home", rssi: -58, rate: 866, channel: 36)
}

struct WifiWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWWifiModel.shared

    var body: some View {
        let s = ctx.size
        let i = ctx.interactive ? m.info : NWWifiModel.sample
        VStack(spacing: s * 0.04) {
            if let i, i.powered {
                Image(systemName: "wifi", variableValue: i.connected ? Double(i.bars) / 4 : 0)
                    .font(.system(size: s * 0.3, weight: .medium))
                    .foregroundStyle(i.connected ? ctx.accent : Color.secondary)
                Text(NWWifi.name(i)).font(.system(size: s * 0.15, weight: .semibold, design: .rounded))
                if i.connected { Text("\(i.rssi) dBm").font(.system(size: s * 0.12)).foregroundStyle(.secondary) }
            } else {
                Image(systemName: !m.loaded ? "wifi" : (i == nil ? "wifi.exclamationmark" : "wifi.slash"))
                    .font(.system(size: s * 0.3, weight: .medium)).foregroundStyle(.secondary)
                Text(i == nil ? (m.loaded ? "No Wi-Fi" : "…") : "Off").font(.system(size: s * 0.15, weight: .semibold, design: .rounded))
            }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .nwTile(ctx, width: 1.3)
        .nwLifecycle(ctx, start: m.acquire, stop: m.release)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .help(i.map { NWWifi.name($0) } ?? "Wi-Fi")
    }
}

struct WifiWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Show Details…") { ctx.openPopover() }
        Button("Open Wi-Fi Settings") { NW.openURL("x-apple.systempreferences:com.apple.wifi-settings-extension") }
    }
}

struct WifiWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWWifiModel.shared

    var body: some View {
        let i = ctx.interactive ? m.info : NWWifiModel.sample
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Wi-Fi", symbol: "wifi") { if ctx.interactive { m.refresh() } }
            if let i {
                nwRow("Network", NWWifi.name(i))
                if i.connected {
                    nwRow("Signal", "\(i.rssi) dBm, \(NWWifi.quality(i.rssi))")
                    nwBar(Double(i.bars) / 4, color: ctx.accent)
                    nwRow("Link speed", NW.number(i.rate, decimals: 0) + " Mbit/s")
                    if let c = i.channel { nwRow("Channel", "\(c)") }
                    if i.ssid == nil {
                        Text("macOS only gives the network name to apps that have Location Services. DockDock doesn't ask for it.")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                }
                nwAction(i.powered ? "Turn Wi-Fi Off" : "Turn Wi-Fi On", symbol: "power") { m.setPower(!i.powered) }
            } else {
                Text(m.loaded ? "This Mac has no Wi-Fi interface." : "Reading…").foregroundStyle(.secondary)
            }
            nwAction("Open Wi-Fi Settings", symbol: "gearshape") { NW.openURL("x-apple.systempreferences:com.apple.wifi-settings-extension") }
        }
        .nwPopover()
        .onAppear { if ctx.interactive { m.acquire() } }
        .onDisappear { if ctx.interactive { m.release() } }
    }
}

// MARK: - 7. VPN

struct NWVPNService: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let state: String   // Connected, Connecting, Disconnected, Disconnecting, Invalid

    var connected: Bool { state == "Connected" }
    var busy: Bool { state == "Connecting" || state == "Disconnecting" }
}

enum NWVPN {
    /// Parses `scutil --nc list`: lines like `* (Connected)  UUID VPN (com.example) "Work VPN"  [VPN:IKEv2]`.
    static func parse(_ text: String) -> [NWVPNService] {
        text.split(separator: "\n").compactMap { line in
            guard let open = line.firstIndex(of: "("), let close = line[open...].firstIndex(of: ")"),
                  line.contains("\"") else { return nil }
            let state = String(line[line.index(after: open)..<close])
            guard ["Connected", "Connecting", "Disconnected", "Disconnecting", "Invalid"].contains(state) else { return nil }
            let parts = line.split(separator: "\"", omittingEmptySubsequences: false)
            guard parts.count >= 3, !parts[1].isEmpty else { return nil }
            return NWVPNService(name: String(parts[1]), state: state)
        }
    }

    /// What the tile says: the connected service, else "Off", else "No VPN".
    static func summary(_ list: [NWVPNService]) -> (text: String, on: Bool) {
        if let c = list.first(where: \.connected) { return (c.name, true) }
        if let b = list.first(where: \.busy) { return (b.state + "…", false) }
        return (list.isEmpty ? "No VPN" : "Off", false)
    }
}

final class NWVPNModel: ObservableObject {
    static let shared = NWVPNModel()
    @Published private(set) var services: [NWVPNService] = []
    @Published private(set) var loaded = false
    private var reading = false
    private lazy var sampler = NWSampler(interval: 20, tick: { [weak self] in self?.refresh() })
    private init() {}
    func acquire() { sampler.acquire() }
    func release() { sampler.release() }

    func refresh() {
        guard !reading else { return }
        reading = true
        NW.run("/usr/sbin/scutil", ["--nc", "list"]) { _, out in
            self.services = NWVPN.parse(out)
            self.loaded = true
            self.reading = false
        }
    }

    func toggle(_ s: NWVPNService) {
        NW.run("/usr/sbin/scutil", ["--nc", s.connected || s.state == "Connecting" ? "stop" : "start", s.name]) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.refresh() }
        }
    }

    static let sample = [NWVPNService(name: "Work VPN", state: "Connected"), NWVPNService(name: "Home", state: "Disconnected")]
}

struct VPNWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWVPNModel.shared

    var body: some View {
        let s = ctx.size
        let list = ctx.interactive ? m.services : NWVPNModel.sample
        let sum = NWVPN.summary(list)
        VStack(spacing: s * 0.04) {
            Image(systemName: sum.on ? "lock.shield.fill" : "lock.shield")
                .font(.system(size: s * 0.3, weight: .medium))
                .foregroundStyle(sum.on ? Color.green : Color.secondary)
            Text(sum.text).font(.system(size: s * 0.15, weight: .semibold, design: .rounded))
            if sum.on { Text("VPN on").font(.system(size: s * 0.12)).foregroundStyle(.secondary) }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .nwTile(ctx, width: 1.3)
        .nwLifecycle(ctx, start: m.acquire, stop: m.release)
        .onTapGesture {
            guard ctx.interactive else { return }
            // One VPN: a click switches it. Several: pick in the popover.
            if m.services.count == 1, let only = m.services.first { m.toggle(only) } else { ctx.openPopover() }
        }
        .help(list.isEmpty ? "No VPN set up in System Settings" : "VPN: " + list.map { "\($0.name) (\($0.state))" }.joined(separator: ", "))
    }
}

struct VPNWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWVPNModel.shared
    var body: some View {
        ForEach(ctx.interactive ? m.services : []) { s in
            Button((s.connected ? "Disconnect " : "Connect ") + s.name) { m.toggle(s) }
        }
        Button("Open VPN Settings") { NW.openURL("x-apple.systempreferences:com.apple.Network-Settings.extension") }
    }
}

struct VPNWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWVPNModel.shared

    var body: some View {
        let list = ctx.interactive ? m.services : NWVPNModel.sample
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("VPN", symbol: "lock.shield") { if ctx.interactive { m.refresh() } }
            if list.isEmpty {
                Text(m.loaded ? "No VPN is set up in System Settings. VPNs from other apps (WireGuard, a company client) aren't listed here." : "Reading…")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(list) { s in
                HStack {
                    Circle().fill(s.connected ? Color.green : (s.busy ? Color.orange : Color.secondary.opacity(0.5))).frame(width: 8, height: 8)
                    Text(s.name).lineLimit(1)
                    Spacer()
                    Text(s.state).font(.caption).foregroundStyle(.secondary)
                    Button(s.connected ? "Disconnect" : "Connect") { m.toggle(s) }.controlSize(.small).disabled(s.busy)
                }
                .font(.system(size: 12))
            }
        }
        .nwPopover(width: 300)
        .onAppear { if ctx.interactive { m.acquire() } }
        .onDisappear { if ctx.interactive { m.release() } }
    }
}

// MARK: - 8. Local IP

struct NWAddress: Identifiable, Equatable {
    var id: String { name + address }
    let name: String
    let address: String
    let v6: Bool
}

enum NWLocalIP {
    /// The address to show: en0's IPv4, else another en* IPv4, else any other IPv4.
    static func primary(_ list: [NWAddress]) -> NWAddress? {
        let v4 = list.filter { !$0.v6 }
        return v4.first { $0.name == "en0" } ?? v4.first { $0.name.hasPrefix("en") } ?? v4.first
    }

    static func isLinkLocal(_ a: String) -> Bool { a.hasPrefix("169.254.") || a.lowercased().hasPrefix("fe80") }

    static func kind(_ name: String) -> String {
        if name.hasPrefix("utun") { return "Tunnel / VPN" }
        if name.hasPrefix("bridge") { return "Bridge" }
        if name == "en0" { return "Primary" }
        if name.hasPrefix("en") { return "Network" }
        return "Other"
    }

    static func read() -> [NWAddress] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var out: [NWAddress] = []
        var cursor = head
        while let ifa = cursor {
            cursor = ifa.pointee.ifa_next
            let flags = Int32(ifa.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, let sa = ifa.pointee.ifa_addr else { continue }
            let family = sa.pointee.sa_family
            guard family == UInt8(AF_INET) || family == UInt8(AF_INET6) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let addr = String(cString: host).split(separator: "%").first.map(String.init) ?? ""
            guard !addr.isEmpty, !isLinkLocal(addr) else { continue }
            out.append(NWAddress(name: String(cString: ifa.pointee.ifa_name), address: addr, v6: family == UInt8(AF_INET6)))
        }
        return out
    }
}

final class NWLocalIPModel: ObservableObject {
    static let shared = NWLocalIPModel()
    @Published private(set) var addresses: [NWAddress] = []
    @Published private(set) var copied = false
    private lazy var sampler = NWSampler(interval: 30, tick: { [weak self] in self?.addresses = NWLocalIP.read() })
    private init() {}
    func acquire() { sampler.acquire() }
    func release() { sampler.release() }
    func refresh() { addresses = NWLocalIP.read() }

    func copy(_ s: String) {
        NW.copy(s)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.copied = false }
    }

    static let sample = [NWAddress(name: "en0", address: "192.168.1.23", v6: false),
                         NWAddress(name: "en0", address: "2001:db8::1c2a", v6: true),
                         NWAddress(name: "utun4", address: "10.8.0.2", v6: false)]
}

struct LocalIPWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWLocalIPModel.shared

    var body: some View {
        let list = ctx.interactive ? m.addresses : NWLocalIPModel.sample
        let p = NWLocalIP.primary(list)
        nwValueTile(ctx, symbol: "network", caption: m.copied && ctx.interactive ? "Copied" : "Local IP",
                    value: p?.address ?? "Offline", detail: p.map { NWLocalIP.kind($0.name) + " · " + $0.name })
            .nwTile(ctx, width: 1.6)
            .nwLifecycle(ctx, start: m.acquire, stop: m.release)
            .onTapGesture { if ctx.interactive, let p { m.copy(p.address) } }
            .help(p.map { "\($0.address) – click to copy" } ?? "No network address")
    }
}

struct LocalIPWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWLocalIPModel.shared
    var body: some View {
        Button("All Addresses…") { ctx.openPopover() }
        if ctx.interactive, let p = NWLocalIP.primary(m.addresses) { Button("Copy \(p.address)") { m.copy(p.address) } }
        Button("Open Network Settings") { NW.openURL("x-apple.systempreferences:com.apple.Network-Settings.extension") }
    }
}

struct LocalIPWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWLocalIPModel.shared

    var body: some View {
        let list = ctx.interactive ? m.addresses : NWLocalIPModel.sample
        VStack(alignment: .leading, spacing: 6) {
            nwPopoverHeader("Addresses", symbol: "network") { if ctx.interactive { m.refresh() } }
            if list.isEmpty { Text("No network address. This Mac looks offline.").foregroundStyle(.secondary) }
            ForEach(list) { a in
                Button { m.copy(a.address) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(a.address).font(.system(size: 12, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.6)
                            Text("\(a.name) · \(NWLocalIP.kind(a.name))\(a.v6 ? " · IPv6" : "")").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "doc.on.doc").font(.system(size: 10)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5).mwRow().contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Text(m.copied ? "Copied" : "Click an address to copy it.").font(.caption).foregroundStyle(.tertiary)
        }
        .nwPopover(width: 300)
        .onAppear { if ctx.interactive { m.acquire() } }
        .onDisappear { if ctx.interactive { m.release() } }
    }
}

// MARK: - 9. Top Processes

struct NWProc: Identifiable, Equatable {
    var id: String { "\(name)-\(cpu)-\(rssKB)" }
    let cpu: Double
    let rssKB: Int
    let name: String
}

enum NWProcesses {
    /// Parses `ps -Aceo pcpu=,rss=,comm=` (command names may contain spaces).
    static func parse(_ text: String) -> [NWProc] {
        text.split(separator: "\n").compactMap { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            let f = t.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard f.count == 3, let cpu = Double(f[0].replacingOccurrences(of: ",", with: ".")), let rss = Int(f[1]) else { return nil }
            return NWProc(cpu: cpu, rssKB: rss, name: String(f[2]).trimmingCharacters(in: .whitespaces))
        }
    }

    /// Several helper processes of one app add up under one name.
    static func grouped(_ list: [NWProc]) -> [NWProc] {
        var byName: [String: (Double, Int)] = [:]
        for p in list { let o = byName[p.name] ?? (0, 0); byName[p.name] = (o.0 + p.cpu, o.1 + p.rssKB) }
        return byName.map { NWProc(cpu: $0.value.0, rssKB: $0.value.1, name: $0.key) }
    }

    static func topCPU(_ list: [NWProc], _ n: Int) -> [NWProc] {
        Array(grouped(list).sorted { ($0.cpu, $1.name) > ($1.cpu, $0.name) }.prefix(n))
    }

    static func topMemory(_ list: [NWProc], _ n: Int) -> [NWProc] {
        Array(grouped(list).sorted { ($0.rssKB, $1.name) > ($1.rssKB, $0.name) }.prefix(n))
    }

    static func memory(_ kb: Int) -> String { NW.bytes(Int64(kb) * 1024) }
}

final class NWProcessesModel: ObservableObject {
    static let shared = NWProcessesModel()
    @Published private(set) var all: [NWProc] = []
    @Published var byMemory = false
    private var reading = false
    private lazy var sampler = NWSampler(interval: 10, tick: { [weak self] in self?.refresh() },
                                         onStop: { [weak self] in self?.all = [] })
    private init() {}
    func acquire() { sampler.acquire() }
    func release() { sampler.release() }

    func refresh() {
        guard !reading else { return }
        reading = true
        NW.run("/bin/ps", ["-Aceo", "pcpu=,rss=,comm="]) { _, out in
            self.all = NWProcesses.parse(out)
            self.reading = false
        }
    }

    static let sample = [NWProc(cpu: 42.5, rssKB: 900_000, name: "Safari"), NWProc(cpu: 18, rssKB: 310_000, name: "WindowServer"),
                         NWProc(cpu: 9.1, rssKB: 120_000, name: "Xcode"), NWProc(cpu: 4, rssKB: 2_100_000, name: "Slack"),
                         NWProc(cpu: 1.2, rssKB: 80_000, name: "Finder")]
}

struct TopProcessesWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWProcessesModel.shared

    var body: some View {
        let list = ctx.interactive ? m.all : NWProcessesModel.sample
        let top = NWProcesses.topCPU(list, 1).first
        nwValueTile(ctx, symbol: "list.number", caption: "Top CPU", value: top.map { NW.number($0.cpu, decimals: 0) + " %" } ?? "…",
                    detail: top?.name)
            .nwTile(ctx, width: 1.4)
            .nwLifecycle(ctx, start: m.acquire, stop: m.release)
            .onTapGesture { if ctx.interactive { ctx.openPopover() } }
            .help("The busiest app right now")
    }
}

struct TopProcessesWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Show Top Processes…") { ctx.openPopover() }
        Button("Open Activity Monitor") { NW.openApp("/System/Applications/Utilities/Activity Monitor.app") }
    }
}

struct TopProcessesWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWProcessesModel.shared

    var body: some View {
        let byMemory = m.byMemory
        let list = ctx.interactive ? m.all : NWProcessesModel.sample
        let rows = byMemory ? NWProcesses.topMemory(list, 8) : NWProcesses.topCPU(list, 8)
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Top Processes", symbol: "list.number") { if ctx.interactive { m.refresh() } }
            Picker("", selection: $m.byMemory) { Text("CPU").tag(false); Text("Memory").tag(true) }
                .pickerStyle(.segmented).labelsHidden()
            if rows.isEmpty { Text("Reading…").foregroundStyle(.secondary) }
            ForEach(rows) { p in
                nwRow(p.name, byMemory ? NWProcesses.memory(p.rssKB) : NW.number(p.cpu, decimals: 1) + " %")
            }
            nwAction("Open Activity Monitor", symbol: "waveform.path.ecg") { NW.openApp("/System/Applications/Utilities/Activity Monitor.app") }
        }
        .nwPopover()
        .onAppear { if ctx.interactive { m.acquire() } }
        .onDisappear { if ctx.interactive { m.release() } }
    }
}

// MARK: - 10. About This Mac

enum NWAbout {
    /// "Apple M5 Pro" -> "M5 Pro"; Intel names lose their clock text.
    static func shortChip(_ brand: String) -> String {
        var s = brand.replacingOccurrences(of: "Apple ", with: "")
        for junk in ["(R)", "(TM)", "CPU ", "@"] { s = s.replacingOccurrences(of: junk, with: "") }
        if let at = s.range(of: " 2.") ?? s.range(of: " 3.") { s = String(s[..<at.lowerBound]) }
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// 25_769_803_776 -> "24 GB" (memory is binary, Apple calls it GB).
    static func memory(_ bytes: UInt64) -> String { "\(Int((Double(bytes) / 1_073_741_824).rounded())) GB" }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(cString: buf)
    }

    static func serial() -> String? {
        let e = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard e != 0 else { return nil }
        defer { IOObjectRelease(e) }
        return IORegistryEntryCreateCFProperty(e, kIOPlatformSerialNumberKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
    }

    struct Info: Equatable {
        var chip: String
        var model: String
        var memory: String
        var os: String
        var build: String
        var serial: String?
        var cores: Int
    }

    static func read() -> Info {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        var mem: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &mem, &size, nil, 0)
        return Info(chip: shortChip(sysctlString("machdep.cpu.brand_string") ?? "Unknown"), model: sysctlString("hw.model") ?? "",
                    memory: memory(mem), os: "macOS \(v.majorVersion).\(v.minorVersion)", build: sysctlString("kern.osversion") ?? "",
                    serial: serial(), cores: ProcessInfo.processInfo.processorCount)
    }

    static let sample = Info(chip: "M5 Pro", model: "Mac17,8", memory: "24 GB", os: "macOS 27.2", build: "26C60", serial: "ABCDE12345", cores: 18)
}

struct AboutMacWidget: View {
    let ctx: WidgetContext
    var body: some View {
        let i = ctx.interactive ? NWAbout.read() : NWAbout.sample
        nwValueTile(ctx, symbol: "laptopcomputer", caption: i.os, value: i.chip, detail: "\(i.memory) · \(i.cores) cores")
            .nwTile(ctx, width: 1.5)
            .onTapGesture { if ctx.interactive { ctx.openPopover() } }
            .help("About this Mac")
    }
}

struct AboutMacWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Show Details…") { ctx.openPopover() }
        Button("Open About in System Settings") { NW.openURL("x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension") }
    }
}

struct AboutMacWidgetPopover: View {
    let ctx: WidgetContext
    var body: some View {
        let i = ctx.interactive ? NWAbout.read() : NWAbout.sample
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("About This Mac", symbol: "laptopcomputer")
            nwRow("Chip", i.chip)
            nwRow("Memory", i.memory)
            nwRow("Cores", "\(i.cores)")
            nwRow("Model", i.model)
            nwRow("System", i.os + (i.build.isEmpty ? "" : " (\(i.build))"))
            if let s = i.serial { nwRow("Serial number", s) }
            nwAction("Copy as Text", symbol: "doc.on.doc") {
                NW.copy("\(i.chip), \(i.memory), \(i.os) (\(i.build)), \(i.model)" + (i.serial.map { ", serial \($0)" } ?? ""))
            }
            nwAction("Open About in System Settings", symbol: "gearshape") {
                NW.openURL("x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension")
            }
        }
        .nwPopover()
    }
}

// MARK: - 11. Time Machine

enum NWTimeMachine {
    struct Status: Equatable {
        var last: Date?
        var destination: String?
        var configured: Bool
    }

    /// Reads the newest snapshot date across all destinations from the Time Machine preferences.
    static func parse(_ prefs: [String: Any]) -> Status {
        let dests = prefs["Destinations"] as? [[String: Any]] ?? []
        var last: Date?
        var name: String?
        for d in dests {
            let dates = d["SnapshotDates"] as? [Date] ?? []
            if let m = dates.max(), last == nil || m > last! { last = m; name = d["LastKnownVolumeName"] as? String }
        }
        return Status(last: last, destination: name ?? (dests.first?["LastKnownVolumeName"] as? String), configured: !dests.isEmpty)
    }

    static func read() -> Status {
        parse(NSDictionary(contentsOfFile: "/Library/Preferences/com.apple.TimeMachine.plist") as? [String: Any] ?? [:])
    }

    /// Orange after a week without a backup, red after a month.
    static func color(_ last: Date?, now: Date = Date(), base: Color) -> Color {
        guard let last else { return .secondary }
        let days = now.timeIntervalSince(last) / 86400
        return days > 30 ? .red : (days > 7 ? .orange : base)
    }
}

final class NWTimeMachineModel: ObservableObject {
    static let shared = NWTimeMachineModel()
    @Published private(set) var status: NWTimeMachine.Status?
    @Published private(set) var started = false
    private lazy var sampler = NWSampler(interval: 600, tick: { [weak self] in self?.refresh() })
    private init() {}
    func acquire() { sampler.acquire() }
    func release() { sampler.release() }
    func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let s = NWTimeMachine.read()
            DispatchQueue.main.async { self.status = s }
        }
    }
    func backUpNow() {
        NW.run("/usr/bin/tmutil", ["startbackup", "--auto"]) { _, _ in
            self.started = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { self.refresh() }
        }
    }
    static let sample = NWTimeMachine.Status(last: Date().addingTimeInterval(-3 * 3600), destination: "Backup", configured: true)
}

struct TimeMachineWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWTimeMachineModel.shared

    var body: some View {
        let st = ctx.interactive ? m.status : NWTimeMachineModel.sample
        let text: String = {
            guard let st else { return "…" }
            if let l = st.last { return NW.ago(Date().timeIntervalSince(l)) }
            return st.configured ? "No backup" : "Not set up"
        }()
        nwValueTile(ctx, symbol: "clock.arrow.circlepath", caption: "Backup", value: text, detail: st?.destination,
                    valueColor: st.map { NWTimeMachine.color($0.last, base: Color.primary) })
            .nwTile(ctx, width: 1.5)
            .nwLifecycle(ctx, start: m.acquire, stop: m.release)
            .onTapGesture { if ctx.interactive { ctx.openPopover() } }
            .help("Last Time Machine backup")
    }
}

struct TimeMachineWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Back Up Now") { NWTimeMachineModel.shared.backUpNow() }
        Button("Open Time Machine Settings") { NW.openURL("x-apple.systempreferences:com.apple.Time-Machine-Settings.extension") }
    }
}

struct TimeMachineWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWTimeMachineModel.shared

    var body: some View {
        let st = ctx.interactive ? m.status : NWTimeMachineModel.sample
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Time Machine", symbol: "clock.arrow.circlepath") { if ctx.interactive { m.refresh() } }
            if let st {
                if let l = st.last {
                    nwRow("Last backup", mwFormatter("EEE d MMM, HH:mm").string(from: l))
                    nwRow("Disk", st.destination ?? "–")
                } else {
                    Text(st.configured ? "No backup has finished yet." : "Time Machine isn't set up on this Mac.")
                        .foregroundStyle(.secondary)
                }
            }
            if st?.configured == true {
                nwAction(m.started ? "Backup started" : "Back Up Now", symbol: "arrow.triangle.2.circlepath") { m.backUpNow() }
            }
            nwAction("Open Time Machine Settings", symbol: "gearshape") {
                NW.openURL("x-apple.systempreferences:com.apple.Time-Machine-Settings.extension")
            }
        }
        .nwPopover()
        .onAppear { if ctx.interactive { m.refresh() } }
    }
}

// MARK: - 12. Sleep & Screen Saver

enum NWPower {
    struct Action: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let hint: String
    }

    static let actions = [
        Action(id: "display", title: "Sleep Display", symbol: "display", hint: "Turns the screen off. It locks if macOS asks for a password right away."),
        Action(id: "saver", title: "Start Screen Saver", symbol: "sparkles.tv", hint: "Starts the screen saver now."),
        Action(id: "sleep", title: "Sleep Mac", symbol: "moon.zzz", hint: "Puts the whole Mac to sleep."),
    ]

    static func perform(_ id: String) {
        switch id {
        case "display": NW.run("/usr/bin/pmset", ["displaysleepnow"])
        case "sleep": NW.run("/usr/bin/pmset", ["sleepnow"])
        case "saver": NW.openApp("/System/Library/CoreServices/ScreenSaverEngine.app")
        default: break
        }
    }
}

struct PowerActionsWidget: View {
    let ctx: WidgetContext
    var body: some View {
        Image(systemName: "moon.zzz").font(.system(size: ctx.size * 0.38, weight: .medium)).foregroundStyle(ctx.accent)
            .frame(width: ctx.size, height: ctx.size)
            .tile(width: ctx.size, height: ctx.size, enabled: ctx.tiles)
            .onTapGesture { if ctx.interactive { ctx.openPopover() } }
            .help("Sleep display, screen saver, sleep")
    }
}

struct PowerActionsWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        ForEach(NWPower.actions) { a in Button(a.title) { NWPower.perform(a.id) } }
    }
}

struct PowerActionsWidgetPopover: View {
    let ctx: WidgetContext
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Sleep & Screen Saver", symbol: "moon.zzz")
            ForEach(NWPower.actions) { a in
                nwAction(a.title, symbol: a.symbol) { if ctx.interactive { ctx.closePopover(); NWPower.perform(a.id) } }
                    .help(a.hint)
            }
        }
        .nwPopover()
    }
}
