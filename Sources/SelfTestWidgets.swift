import AppKit
import SwiftUI

/// Self-test checks for the widgets in Sources/Widgets/NewWidgets*.swift. Called from `SelfTest.run`; add checks here,
/// not in SelfTest.swift. `check(ok, message)` prints ok/FAIL like every other check.
enum SelfTestWidgets {
    static func run(_ check: (Bool, String) -> Void) {
        registration(check)
        rendering(check)
        slice1(check)
        slice2(check)
        slice3(check)
        slice4(check)
        SelfTestWidgetAudit.run(check)
    }

    /// Every new widget has a unique id, a name, a known category, a WidgetKind case and a view for each part it declares.
    private static func registration(_ check: (Bool, String) -> Void) {
        let specs = NewWidgets.specs
        let raws = specs.map(\.raw)
        check(Set(raws).count == raws.count && Set(raws).isDisjoint(with: Set(WidgetRegistry.specs.dropLast(specs.count).map(\.raw))),
              "the new widgets have unique ids (\(raws.count) of them)")
        check(specs.allSatisfy { !$0.title.isEmpty && !$0.symbol.isEmpty && WidgetKind.categories.contains($0.category) },
              "every new widget has a name, a symbol and one of the known categories")
        check(specs.allSatisfy { WidgetKind(rawValue: $0.raw) != nil && WidgetKind(rawValue: $0.raw)?.spec != nil },
              "every new widget has a WidgetKind case that finds its registry entry")
        check(Set(WidgetKind.allCases.map(\.rawValue)).count == WidgetKind.allCases.count, "widget kinds are unique")
        check(specs.allSatisfy { $0.widthFactor >= 1 && $0.widthFactor <= 3 }, "new widgets are between 1x and 3x the icon width")
    }

    /// Tile and popover of every new widget render in gallery-preview mode (no timers, no processes, no prompts).
    private static func rendering(_ check: (Bool, String) -> Void) {
        MainActor.assumeIsolated {
            var bad: [String] = []
            for spec in NewWidgets.specs {
                var item = DockItem(kind: .widget)
                item.widget = WidgetKind(rawValue: spec.raw)
                let ctx = WidgetContext(item: item, size: 56, tiles: true, accent: .blue, interactive: false, openPopover: {}, closePopover: {})
                let tile = ImageRenderer(content: WidgetRegistry.view(spec.raw, ctx: ctx).environment(\.colorScheme, .dark))
                let w = tile.nsImage?.size.width ?? 0
                if w < 20 { bad.append(spec.raw) }
                if spec.hasPopover {
                    let pop = ImageRenderer(content: WidgetRegistry.popover(spec.raw, ctx: ctx))
                    if (pop.nsImage?.size.height ?? 0) < 20 { bad.append(spec.raw + " popover") }
                }
            }
            check(bad.isEmpty, "every new widget renders its tile and popover without crashing \(bad)")
        }
    }

    // MARK: Slice 1: Battery Health, CPU Cores, Memory, Thermal State, Volumes

    private static func slice1(_ check: (Bool, String) -> Void) {
        let apple: [String: Any] = ["CycleCount": 214, "DesignCycleCount9C": 1000, "MaxCapacity": 100, "CurrentCapacity": 78,
                                    "ExternalConnected": true, "IsCharging": false,
                                    "BatteryData": ["DesignCapacity": 8579, "AppleRawMaxCapacity": 7980, "NominalChargeCapacity": 9047]]
        let a = NWBatteryInfo.parse(apple)
        check(a.cycles == 214 && a.designCycles == 1000 && a.healthPercent == 93 && a.percent == 78 && a.onAC && !a.charging,
              "battery health reads cycles and capacity from the Apple Silicon layout (\(a.healthPercent ?? -1) %)")
        let intel: [String: Any] = ["CycleCount": 500, "DesignCapacity": 6000, "MaxCapacity": 4500, "CurrentCapacity": 3000, "Temperature": 3120]
        let i = NWBatteryInfo.parse(intel)
        check(i.healthPercent == 75 && i.temperature == 31.2 && i.cycles == 500, "battery health reads the Intel layout and the temperature")
        let fresh: [String: Any] = ["BatteryData": ["DesignCapacity": 5000, "AppleRawMaxCapacity": 5200]]
        check(NWBatteryInfo.parse(fresh).healthPercent == 100 && NWBatteryInfo.parse([:]).healthPercent == nil,
              "battery health is capped at 100 % and missing data stays empty")
        check(NWBatteryInfo.healthColor(90, base: .blue) == .blue && NWBatteryInfo.healthColor(75, base: .blue) == .orange
              && NWBatteryInfo.healthColor(50, base: .blue) == .red, "battery health turns orange below 80 % and red below 60 %")

        let prev: [[UInt32]] = [[100, 50, 850, 0], [0, 0, 1000, 0], [UInt32.max - 9, 0, 0, 0]]
        let cur: [[UInt32]] = [[200, 100, 900, 0], [0, 0, 1100, 0], [10, 0, 0, 0]]
        let u = NWCores.usage(prev: prev, cur: cur)
        check(u.count == 3 && abs(u[0] - 0.75) < 1e-9 && u[1] == 0 && u[2] == 1, "per-core load comes from tick deltas, idle cores read 0 and wrapped counters still work")
        check(NWCores.usage(prev: prev, cur: [cur[0]]).isEmpty, "per-core load is empty when the core count changes between readings")
        let live = NWCores.read()
        check(!live.isEmpty && live.allSatisfy { $0.count == 4 }, "this Mac reports its CPU cores (\(live.count))")

        let mem = NWMemoryInfo.make(pageSize: 16384, anon: 1000, purgeable: 100, wired: 200, compressed: 300, external: 400,
                                    total: 16384 * 4000, swapUsed: 5, swapTotal: 10, pressure: 2)
        check(mem.app == 900 * 16384 && mem.used == 1400 * 16384 && mem.cached == 500 * 16384 && abs(mem.fraction - 0.35) < 1e-9
              && mem.pressureText == "Warning", "memory is split the way Activity Monitor does it")
        check(NWMemoryInfo.make(pageSize: 4096, anon: 10, purgeable: 50, wired: 0, compressed: 0, external: 0, total: 0, swapUsed: 0, swapTotal: 0, pressure: 4).app == 0
              && NWMemoryInfo().fraction == 0, "memory figures never go negative and an empty reading has no fraction")
        if let live = NWMemoryInfo.read() {
            check(live.total > 0 && live.used > 0 && live.used <= live.total, "this Mac's memory reading is plausible (\(NW.bytes(live.used)) of \(NW.bytes(live.total)))")
        } else {
            check(false, "this Mac's memory can be read")
        }

        check(NWThermal.label(.nominal) == "Cool" && NWThermal.label(.critical) == "Critical" && NWThermal.color(.serious, base: .blue) == .orange
              && NWThermal.symbol(.fair) == "thermometer.medium", "thermal states have labels, colours and symbols")

        let big = NWVolume(path: "/", name: "A", total: 1_000_000_000_000, free: 250_000_000_000, removable: false)
        let small = NWVolume(path: "/Volumes/B", name: "B", total: 64_000_000_000, free: 5_000_000_000, removable: true)
        check(abs(big.usedFraction - 0.75) < 1e-9 && !big.low && small.low && NWVolume(path: "x", name: "x", total: 0, free: 0, removable: false).usedFraction == 0,
              "volumes know their used share and warn below 10 % or 10 GB free")
        let vols = NWVolume.read()
        check(vols.contains { $0.path == "/" } && vols.first?.path == "/", "the startup volume is listed first (\(vols.count) volumes)")
        check(NW.bytes(512) == "512 B" && NW.bytes(1_500_000) == "2 MB" && NW.bytes(234_000_000_000) == "234 GB" && NW.bytes(1_200_000_000_000) == "1.2 TB"
              && NW.bytes(-5) == "0 B" && NW.percent(0.456) == "46 %" && NW.percent(2) == "100 %"
              && NW.ago(30) == "just now" && NW.ago(300) == "5 min ago" && NW.ago(7200) == "2 h ago" && NW.ago(3 * 86400) == "3 d ago",
              "byte, percent and time-ago formatters")
        let sampler = NWSampler(interval: 60, tick: {})
        sampler.acquire(); sampler.acquire(); sampler.release()
        let still = sampler.isRunning
        sampler.release(); sampler.release()
        check(still && !sampler.isRunning, "a shared sampler runs until the last widget leaves and then stops (idle stays idle)")
    }

    // MARK: Slice 2: Wi-Fi, VPN, Local IP, Top Processes, About This Mac, Time Machine, Sleep & Screen Saver

    private static func slice2(_ check: (Bool, String) -> Void) {
        check(NWWifi.bars(rssi: -50) == 4 && NWWifi.bars(rssi: -60) == 3 && NWWifi.bars(rssi: -70) == 2 && NWWifi.bars(rssi: -80) == 1
              && NWWifi.bars(rssi: -95) == 0 && NWWifi.bars(rssi: 0) == 0, "Wi-Fi signal strength maps to 0 to 4 bars")
        let off = NWWifiInfo(powered: false, ssid: nil, rssi: 0, rate: 0, channel: nil)
        let hidden = NWWifiInfo(powered: true, ssid: nil, rssi: -60, rate: 300, channel: 6)
        let idle = NWWifiInfo(powered: true, ssid: nil, rssi: 0, rate: 0, channel: nil)
        check(NWWifi.name(off) == "Wi-Fi off" && NWWifi.name(idle) == "Not connected" && NWWifi.name(hidden) == "Wi-Fi"
              && NWWifi.name(NWWifiModel.sample) == "Home" && NWWifi.quality(-50) == "Excellent",
              "Wi-Fi says off, not connected, or falls back to \"Wi-Fi\" when macOS hides the network name")

        let nc = """
        Available network connection services in the current set (*=enabled):
        * (Connected)      3F1A0E2C-1111-2222-3333-444455556666 VPN (com.apple.vpn.ikev2) "Work VPN"      [VPN:IKEv2]
        * (Disconnected)   9A9A0E2C-1111-2222-3333-444455556666 VPN (com.cisco.anyconnect) "Cisco, Home"   [VPN:com.cisco]
          (Connecting)     8B8B0E2C-1111-2222-3333-444455556666 VPN (com.example) "Café VPN" [VPN]
        * (Weird)          0000 VPN "x" [VPN]
        """
        let vpns = NWVPN.parse(nc)
        check(vpns.map(\.name) == ["Work VPN", "Cisco, Home", "Café VPN"] && vpns.map(\.state) == ["Connected", "Disconnected", "Connecting"]
              && NWVPN.parse("Available network connection services in the current set (*=enabled):\n").isEmpty,
              "VPN services are read from scutil's list (names with commas and accents, unknown states skipped)")
        check(NWVPN.summary(vpns) == ("Work VPN", true) && NWVPN.summary([vpns[1]]) == ("Off", false) && NWVPN.summary([]) == ("No VPN", false)
              && NWVPN.summary([vpns[2]]).text == "Connecting…", "the VPN tile says which VPN is on, Off, or No VPN")

        let addrs = [NWAddress(name: "utun4", address: "10.8.0.2", v6: false), NWAddress(name: "en1", address: "10.0.0.5", v6: false),
                     NWAddress(name: "en0", address: "fd00::1", v6: true), NWAddress(name: "en0", address: "192.168.1.9", v6: false)]
        check(NWLocalIP.primary(addrs)?.address == "192.168.1.9" && NWLocalIP.primary(Array(addrs.prefix(2)))?.address == "10.0.0.5"
              && NWLocalIP.primary([addrs[0]])?.address == "10.8.0.2" && NWLocalIP.primary([addrs[2]]) == nil,
              "the local address shown is en0's IPv4, then another en*, then any IPv4")
        check(NWLocalIP.isLinkLocal("169.254.3.4") && NWLocalIP.isLinkLocal("fe80::1") && !NWLocalIP.isLinkLocal("192.168.0.1")
              && NWLocalIP.kind("utun2") == "Tunnel / VPN" && NWLocalIP.kind("en0") == "Primary",
              "link-local addresses are hidden and interfaces get a readable kind")
        check(NWLocalIP.read().allSatisfy { !NWLocalIP.isLinkLocal($0.address) && $0.name != "lo0" }, "listing this Mac's addresses skips loopback and link-local")

        let ps = """
          12.5   204800 WindowServer
           0.0     1024 Google Chrome Helper
          30,0   512000 Google Chrome Helper
           1.5    90000 Finder
        garbage line
        """
        let procs = NWProcesses.parse(ps)
        check(procs.count == 4 && procs[2].cpu == 30 && procs[2].name == "Google Chrome Helper", "ps output is parsed (names with spaces, decimal commas, junk skipped)")
        check(NWProcesses.topCPU(procs, 2).map(\.name) == ["Google Chrome Helper", "WindowServer"] && NWProcesses.topCPU(procs, 1).first?.cpu == 30
              && NWProcesses.topMemory(procs, 1).first?.name == "Google Chrome Helper" && NWProcesses.topMemory(procs, 1).first?.rssKB == 513_024
              && NWProcesses.memory(1_000_000) == "1 GB", "helper processes of one app are added up before ranking")

        check(NWAbout.shortChip("Apple M5 Pro") == "M5 Pro" && NWAbout.shortChip("Intel(R) Core(TM) i7-9750H CPU @ 2.60GHz") == "Intel Core i7-9750H"
              && NWAbout.memory(25_769_803_776) == "24 GB", "chip and memory names are shortened for the tile")
        let about = NWAbout.read()
        check(!about.chip.isEmpty && about.cores > 0 && about.os.hasPrefix("macOS ") && about.memory.hasSuffix("GB"), "this Mac describes itself (\(about.chip), \(about.memory))")

        let d1 = Date(timeIntervalSince1970: 1_780_000_000), d2 = d1.addingTimeInterval(86400)
        let prefs: [String: Any] = ["Destinations": [["SnapshotDates": [d1], "LastKnownVolumeName": "Old"],
                                                      ["SnapshotDates": [d1, d2], "LastKnownVolumeName": "Backup"]]]
        let tm = NWTimeMachine.parse(prefs)
        check(tm.last == d2 && tm.destination == "Backup" && tm.configured, "Time Machine's newest backup is found across destinations")
        let none = NWTimeMachine.parse([:])
        check(none.last == nil && !none.configured && NWTimeMachine.parse(["Destinations": [["LastKnownVolumeName": "X"]]]).configured,
              "Time Machine says not set up when there are no destinations")
        check(NWTimeMachine.color(d1, now: d1.addingTimeInterval(86400), base: .blue) == .blue
              && NWTimeMachine.color(d1, now: d1.addingTimeInterval(8 * 86400), base: .blue) == .orange
              && NWTimeMachine.color(d1, now: d1.addingTimeInterval(40 * 86400), base: .blue) == .red, "a stale backup turns orange after a week and red after a month")
        check(NWPower.actions.map(\.id) == ["display", "saver", "sleep"] && NWPower.actions.allSatisfy { !$0.title.isEmpty && !$0.hint.isEmpty },
              "the sleep widget only offers display sleep, screen saver and sleep (nothing that loses work)")
    }

    /// Deterministic random numbers, so a "random" check can't flake.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    // MARK: Slice 3: Hidden Files, Desktop Icons, Dice & Coin, Generators, Text Tools

    private static func slice3(_ check: (Bool, String) -> Void) {
        check(NWFinderPrefs.truthy(true) == true && NWFinderPrefs.truthy("YES") == true && NWFinderPrefs.truthy("false") == false
              && NWFinderPrefs.truthy(NSNumber(value: 0)) == false && NWFinderPrefs.truthy("maybe") == nil && NWFinderPrefs.truthy(nil) == nil,
              "Finder preferences are read whether they're stored as booleans, numbers or YES/NO text")
        check(NWFinderPrefs.writeArguments(NWFinderPrefs.hiddenFiles, on: true) == ["write", "com.apple.finder", "AppleShowAllFiles", "-bool", "true"]
              && NWFinderPrefs.writeArguments(NWFinderPrefs.desktopIcons, on: false).suffix(2) == ["-bool", "false"]
              && NWFinderPrefs.desktopIcons.onByDefault && !NWFinderPrefs.hiddenFiles.onByDefault,
              "the Finder toggles write the right preference (nothing is written in the self-test)")

        check(NWDice.parse("d6") == NWDiceSpec(count: 1, sides: 6, modifier: 0) && NWDice.parse("3D6+2") == NWDiceSpec(count: 3, sides: 6, modifier: 2)
              && NWDice.parse(" 2d10 - 1 ") == NWDiceSpec(count: 2, sides: 10, modifier: -1) && NWDice.parse("d1") == nil && NWDice.parse("0d6") == nil
              && NWDice.parse("51d6") == nil && NWDice.parse("d6+x") == nil && NWDice.parse("six") == nil && NWDice.parse("") == nil,
              "dice notation (d6, 3d6+2, 2d10-1) is parsed and nonsense or huge values are refused")
        var g = Seeded(state: 42)
        let spec = NWDiceSpec(count: 3, sides: 6, modifier: 2)
        let rolls = (0..<300).map { _ in NWDice.roll(spec, using: &g) }
        check(rolls.allSatisfy { $0.rolls.count == 3 && $0.rolls.allSatisfy { (1...6).contains($0) } && $0.total == $0.rolls.reduce(0, +) + 2 }
              && Set(rolls.flatMap(\.rolls)).count == 6, "dice rolls stay within 1 to the number of sides, add the modifier, and use every face")
        let flips = (0..<200).map { _ in NWDice.flip(using: &g) }
        check(Set(flips.map(\.total)) == [0, 1] && flips.allSatisfy { $0.isCoin } && NWDice.display(flips.first { $0.total == 1 }!) == "Heads",
              "the coin lands on both sides")
        check(NWDice.detail(NWRoll(label: "3d6+2", rolls: [4, 1, 6], total: 13, isCoin: false), modifier: 2) == "3d6+2 = 4 + 1 + 6 + 2 = 13"
              && NWDice.detail(NWRoll(label: "d20", rolls: [17], total: 17, isCoin: false)) == "d20 = 17"
              && NWDice.detail(NWRoll(label: "2d6-1", rolls: [3, 3], total: 5, isCoin: false), modifier: -1) == "2d6-1 = 3 + 3 - 1 = 5"
              && NWDiceSpec(count: 1, sides: 20, modifier: 0).text == "d20" && NWDiceSpec(count: 2, sides: 6, modifier: -1).text == "2d6-1",
              "a roll is explained as a sum and dice are written back in notation")

        let ambiguous = Set("lIO01")
        let pws = (0..<200).map { _ in NWGen.password(length: 12, symbols: true, using: &g) }
        check(pws.allSatisfy { $0.count == 12 && !$0.contains { ambiguous.contains($0) } && $0.contains { $0.isLowercase } && $0.contains { $0.isUppercase }
                && $0.contains { $0.isNumber } && $0.contains { NWGen.symbols.contains($0) } } && Set(pws).count == pws.count,
              "generated passwords have every kind of character, no look-alikes, and differ each time")
        let plain = NWGen.password(length: 20, symbols: false, using: &g)
        check(plain.allSatisfy { $0.isLetter || $0.isNumber } && NWGen.password(length: 1, symbols: true, using: &g).count == 4
              && NWGen.password(length: 500, symbols: true, using: &g).count == 64 && NWGen.entropyBits(length: 20, symbols: true) > NWGen.entropyBits(length: 20, symbols: false),
              "passwords without symbols have none, lengths are clamped to 4...64 and symbols add randomness")
        let lorem = NWGen.lorem(words: 30, using: &g)
        check(lorem.hasPrefix("Lorem ipsum dolor sit amet") && lorem.hasSuffix(".") && lorem.split(separator: " ").count == 30
              && NWGen.lorem(words: 1, using: &g) == "Lorem." && NWGen.lorem(words: 9999, using: &g).split(separator: " ").count == 500,
              "lorem ipsum opens classically, has the asked number of words and ends in a full stop")
        check(UUID(uuidString: NWGen.value("uuid", passwordLength: 20, symbols: true, loremWords: 30)) != nil
              && NWGen.value("unix", passwordLength: 20, symbols: true, loremWords: 30, now: Date(timeIntervalSince1970: 1_780_000_000)) == "1780000000"
              && NWGen.value("password", passwordLength: 16, symbols: false, loremWords: 30).count == 16, "UUIDs, Unix time and passwords come out in the right shape")

        check(NWText.transform("upper", "Hello wörld") == "HELLO WÖRLD" && NWText.transform("lower", "Hello") == "hello"
              && NWText.transform("title", "the QUICK brown fox") == "The Quick Brown Fox" && NWText.transform("plain", "x") == "x",
              "text tools change case")
        check(NWText.transform("trim", "  a  \n\n\n\n b\t \n") == "a\n\nb" && NWText.transform("sort", "b10\nb2\na") == "a\nb2\nb10"
              && NWText.transform("unique", "a\nb\na\nc\nb") == "a\nb\nc",
              "text tools trim, sort (numbers in order) and remove duplicate lines")
        check(NWText.transform("slug", "Héllo, Wörld! 2026 — ready?") == "hello-world-2026-ready" && NWText.transform("slug", "!!!") == "",
              "a URL slug drops accents and punctuation")
        let st = NWText.stats("one two\nthree")
        check(st.chars == 13 && st.words == 3 && st.lines == 2 && NWText.stats("").lines == 0, "text statistics count characters, words and lines")
    }

    // MARK: Slice 4: Week Number, Moon Phase, Mac Tips, Counter, Eye Break, Focus

    private static func slice4(_ check: (Bool, String) -> Void) {
        let utc = TimeZone(identifier: "UTC")!
        func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = utc
            return c.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
        }
        let dec31 = NWWeek.info(date(2026, 12, 31), timeZone: utc)
        check(dec31.week == 53 && dec31.yearOfWeek == 2026 && dec31.dayOfYear == 365 && dec31.daysLeft == 0 && dec31.quarter == 4,
              "week numbers follow ISO 8601 (31 Dec 2026 is week 53)")
        let jan1 = NWWeek.info(date(2027, 1, 1), timeZone: utc)
        check(jan1.week == 53 && jan1.yearOfWeek == 2026 && jan1.dayOfYear == 1 && jan1.quarter == 1 && jan1.daysInYear == 365,
              "the first days of January can still belong to last year's last week")
        let leap = NWWeek.info(date(2028, 3, 1), timeZone: utc)
        check(leap.daysInYear == 366 && leap.dayOfYear == 61 && leap.quarter == 1 && NWWeek.info(date(2026, 9, 1), timeZone: utc).week == 36,
              "leap years have 366 days and week 36 starts in early September")

        let newMoon = NWMoon.cycle(date(2024, 4, 8, 18)), fullMoon = NWMoon.cycle(date(2024, 1, 25, 18))
        check((newMoon < 0.04 || newMoon > 0.96) && abs(fullMoon - 0.5) < 0.04, "the moon cycle matches the new moon of 8 Apr 2024 and the full moon of 25 Jan 2024")
        check(NWMoon.phase(0).name == "New Moon" && NWMoon.phase(0.25).name == "First Quarter" && NWMoon.phase(0.5).symbol == "moonphase.full.moon"
              && NWMoon.phase(0.75).name == "Last Quarter" && NWMoon.phase(0.99).name == "New Moon" && NWMoon.phase(0.1).name == "Waxing Crescent"
              && abs(NWMoon.illumination(0.5) - 1) < 1e-9 && NWMoon.illumination(0) < 1e-9 && abs(NWMoon.illumination(0.25) - 0.5) < 1e-9,
              "moon phases have names, symbols and an illuminated share")
        let now = date(2026, 12, 9)
        let nextFull = NWMoon.next(0.5, after: now), nextNew = NWMoon.next(0, after: now)
        check(nextFull > now && nextFull.timeIntervalSince(now) <= 29.6 * 86400 && abs(NWMoon.cycle(nextFull) - 0.5) < 0.01
              && nextNew > now && (NWMoon.cycle(nextNew) < 0.01 || NWMoon.cycle(nextNew) > 0.99), "the next full and new moon lie within one cycle")

        let tips = NWTips.all
        check(tips.count >= 30 && Set(tips.map(\.keys)).count == tips.count && tips.allSatisfy { !$0.keys.isEmpty && !$0.text.isEmpty },
              "every Mac tip has keys and text, and no tip is listed twice (\(tips.count) tips)")
        check(NWTips.tip(day: 5) == NWTips.tip(day: 5) && NWTips.tip(day: 5, offset: 1) == NWTips.tip(day: 6) && NWTips.tip(day: -1) == tips.last
              && NWTips.tip(day: 0, offset: tips.count) == NWTips.tip(day: 0), "the tip of the day is stable, a click steps to the next and it wraps around")

        check(NWCounter.value(count: "5", day: "2026-12-09", today: "2026-12-09", daily: true) == 5
              && NWCounter.value(count: "5", day: "2026-12-08", today: "2026-12-09", daily: true) == 0
              && NWCounter.value(count: "5", day: "2026-12-08", today: "2026-12-09", daily: false) == 5
              && NWCounter.value(count: nil, day: nil, today: "x", daily: true) == 0 && NWCounter.value(count: "-3", day: "x", today: "x", daily: true) == 0,
              "a daily counter starts again on a new day, a total counter doesn't, and bad data reads 0")

        var eye = NWEyeBreak()
        let t0 = Date(timeIntervalSince1970: 1_780_000_000)
        check(eye.phase == .stopped && !eye.advance(now: t0.addingTimeInterval(9999)), "a stopped eye break never changes phase")
        eye.start(now: t0)
        check(eye.phase == .working && eye.remaining(now: t0) == 1200 && !eye.advance(now: t0.addingTimeInterval(1199)), "an eye break works for 20 minutes first")
        check(eye.advance(now: t0.addingTimeInterval(1200)) && eye.phase == .resting && eye.remaining(now: t0.addingTimeInterval(1200)) == 20,
              "then asks for 20 seconds of looking away")
        check(eye.advance(now: t0.addingTimeInterval(1221)) && eye.phase == .working && eye.remaining(now: t0.addingTimeInterval(1221)) == 1200,
              "and goes back to work, and so on")
        eye.stop()
        check(eye.phase == .stopped && NWEyeBreak.text(1200) == "20 min" && NWEyeBreak.text(19.2) == "20 s" && NWEyeBreak.text(59) == "59 s" && NWEyeBreak.text(0) == "0 s",
              "stopping ends the cycle and times read as minutes or seconds")

        let assertions = try? JSONSerialization.jsonObject(with: Data("""
        {"data":[{"storeAssertionRecords":[{"assertionUUID":"A","assertionDetails":{"assertionDetailsModeIdentifier":"com.apple.focus.work"}},
        {"assertionUUID":"B","assertionDetails":{"assertionDetailsModeIdentifier":"com.apple.focus.work"}}]}],"header":{"x":1}}
        """.utf8))
        let configs = try? JSONSerialization.jsonObject(with: Data("""
        {"data":[{"modeConfigurations":{"com.apple.focus.work":{"mode":{"modeIdentifier":"com.apple.focus.work","name":"Office"}},
        "com.apple.focus.reading":{"mode":{"modeIdentifier":"com.apple.focus.reading","name":"Reading"}}}}]}
        """.utf8))
        let modes = assertions.map(NWFocus.activeModes) ?? []
        let names = configs.map(NWFocus.names) ?? [:]
        check(modes == ["com.apple.focus.work"] && names["com.apple.focus.work"] == "Office" && NWFocus.name(modes[0], names: names) == "Office",
              "the active Focus is found in the Do Not Disturb database and named from its configuration")
        check(NWFocus.activeModes(["data": [["storeAssertionRecords": []]]]).isEmpty && NWFocus.name("com.apple.donotdisturb.mode.default", names: [:]) == "Do Not Disturb"
              && NWFocus.name("com.example.focus.deep-work", names: [:]) == "Deep Work", "no assertion means Focus is off, and unknown modes get a readable name")
        switch NWFocus.read() {
        case .needsAccess, .off, .on: check(true, "reading the Focus state ends in a clear state (needs Full Disk Access, off, or on)")
        }
    }
}
