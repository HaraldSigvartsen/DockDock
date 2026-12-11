import AppKit

/// Self-test checks for the post-3.0 review fixes (log privacy, mouse-down retries, Dock tool time-outs, backup pruning ...).
/// Called from `SelfTest.run`; add checks here, not in SelfTest.swift.
enum SelfTestReview {
    static func run(_ check: (Bool, String) -> Void) {
        logPrivacy(check)
        mouseHold(check)
        dockToolTimeout(check)
        backupPruning(check)
        weatherClamp(check)
    }

    static func weatherClamp(_ check: (Bool, String) -> Void) {
        var r = WeatherModel.Reading(temp: 1e300, code: 1, fetched: Date())
        r.feelsLike = -1e30; r.wind = 1e19; r.hourly = [WMHour(time: Date(), temp: 5e20, code: 0, precip: 900)]
        r.daily = [WMDay(date: Date(), high: 1e40, low: -1e40, code: 0, precip: -5, sunrise: nil, sunset: nil, uv: 1e9)]
        let c = r.clamped()
        check(c.temp == 100 && c.feelsLike == -100 && c.wind == 500 && c.hourly[0].temp == 100 && c.hourly[0].precip == 100
              && c.daily[0].high == 100 && c.daily[0].low == -100 && c.daily[0].precip == 0 && c.daily[0].uv == 100
              && Int(c.temp.rounded()) == 100,
              "weather readings are clamped to ±100 so Int(temp.rounded()) can't trap")
        let ok = WeatherModel.Reading(temp: 12.4, code: 3, fetched: Date())
        check(ok.clamped() == ok, "a normal weather reading passes the clamp unchanged")
        let json = #"{"current":{"temperature_2m":1e300,"weather_code":2},"utc_offset_seconds":0}"#
        check(WMWeatherFeed.decode(Data(json.utf8), fetched: Date())?.temp == 100, "WMWeatherFeed.decode clamps an absurd temperature")
    }

    static func backupPruning(_ check: (Bool, String) -> Void) {
        let p = "config.json.bak-"
        // Date order comes from the names, not from file times; today's backup (even the oldest-named) survives; pre-version copies are never touched.
        var names = (1...9).map { p + "2026-01-0\($0)" } + [p + "pre-3.0"]
        var v = ConfigFiles.pruneVictims(names, prefix: p)
        check(v == [p + "2026-01-01"], "backup pruning deletes the oldest by the date in its name and never the pre-version copy")
        v = ConfigFiles.pruneVictims(names, prefix: p, keeping: p + "2026-01-01")
        check(v == [p + "2026-01-02"], "backup pruning never deletes the backup just made, even when its name sorts oldest")
        names = [p + "2026-01-05T101010-2", p + "2026-01-05T101010", p + "2026-01-05", p + "2026-01-04"] + (6...10).map { p + "2026-01-\(String(format: "%02d", $0))" }
        check(ConfigFiles.pruneVictims(names, prefix: p, keep: 6) == [p + "2026-01-04", p + "2026-01-05", p + "2026-01-05T101010"],
              "backup pruning orders same-day names by date, then time, then counter")
        // On disk: old file times don't protect an old backup, and pre-<version> survives pruning.
        let fm = FileManager.default
        let d = SelfTestRobustness.tempDir()
        let url = d.appendingPathComponent("config.json")
        try? Data("v0".utf8).write(to: url)
        let pre = ConfigFiles.keepBeforeVersion(url, version: "9.9")
        check(pre?.lastPathComponent == "config.json.bak-pre-9.9" && ConfigFiles.keepBeforeVersion(url, version: "9.9") == nil,
              "the first copy for a version is kept once as config.json.bak-pre-<version>")
        for i in 0..<12 {
            try? Data("version \(i)".utf8).write(to: url)
            let made = ConfigFiles.backUp(url, now: Date(timeIntervalSince1970: 1_700_000_000 + Double(i) * 86_400))
            // A copy keeps the source's file time: make every backup look brand new except the newest-named ones, to prove the name decides.
            if let made { try? fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000_000 + Double(11 - i) * 86_400)], ofItemAtPath: made.path) }
        }
        let files = (try? fm.contentsOfDirectory(atPath: d.path)) ?? []
        let dated = files.filter { $0.hasPrefix(p) && !$0.hasPrefix(p + "pre-") }
        let texts = dated.compactMap { fm.contents(atPath: d.appendingPathComponent($0).path) }.compactMap { String(data: $0, encoding: .utf8) }
        check(dated.count == ConfigFiles.keepBackups && texts.contains("version 11") && files.contains(p + "pre-9.9"),
              "pruning on disk keeps the newest-named \(ConfigFiles.keepBackups) backups whatever their file times, and the pre-version copy")
    }

    static func dockToolTimeout(_ check: (Bool, String) -> Void) {
        let t = Date()
        let r = RealDockDefaults().run(["30"], tool: "/bin/sleep", timeout: 0.5)
        check(r.status == -2 && Date().timeIntervalSince(t) < 4, "a stuck defaults/killall call is stopped after its time-out and counts as a failure")
        check(RealDockDefaults().run(["hello"], tool: "/bin/echo").out == "hello", "the Dock tool runner still returns a quick tool's trimmed output")
    }

    static func mouseHold(_ check: (Bool, String) -> Void) {
        check(MouseHoldGate.decide(pressed: 0, waited: 0) == .proceed && MouseHoldGate.decide(pressed: 0, waited: 99) == .proceed,
              "window clearance goes ahead when no mouse button is down")
        check(MouseHoldGate.decide(pressed: 1, waited: 0) == .wait(0.25) && MouseHoldGate.decide(pressed: 3, waited: 39) == .wait(0.25),
              "window clearance waits 0.25 s and looks again while a mouse button is down")
        check(MouseHoldGate.decide(pressed: 1, waited: MouseHoldGate.maxWaits) == .giveUp && MouseHoldGate.maxWaits == 40,
              "the wait is bounded: 40 looks (10 s), then it gives up and leaves it to the mouse-up check")
    }

    static func logPrivacy(_ check: (Bool, String) -> Void) {
        let a = LogRedaction.token("Secret Notes App", pid: 412), b = LogRedaction.token("Other App", pid: 412)
        check(!a.contains("Secret") && a.hasPrefix("pid 412 app#") && a == LogRedaction.token("Secret Notes App", pid: 412) && a != b,
              "log tokens carry the pid and a stable hash, never the app name")
        let line = "  12:00:01 [clearance] Secret Notes App window #1a2 overlaps; front: Secret Notes App, Mail window"
        let red = LogRedaction.redact(line, names: ["Secret Notes App", "Secret", "Mail", "Hi", "DockDock"])
        check(!red.contains("Secret") && !red.contains("Mail") && red.contains("[clearance]") && red.contains("overlaps"),
              "Copy Diagnostics' log pass removes running apps' names and keeps the rest")
        check(LogRedaction.redact("DockDock launched, Hi there", names: ["DockDock", "Hi"]) == "DockDock launched, Hi there",
              "the redaction leaves our own name and 1-2 letter names alone")
    }
}
