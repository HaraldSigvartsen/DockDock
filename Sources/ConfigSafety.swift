import Carbon
import Foundation

// MARK: - Reading config.json without losing it
//
// Whatever is in config.json (an older version's shape, a newer version's unknown cases, a hand edit, a truncated
// write from another tool), loading must give a usable config and must not throw the user's setup away. The pieces:
//   - tolerant decoding: a field that can't be read falls back to its default, a list element that can't be read is
//     left out; both are counted (`DecodeIssues`) so the loader knows the file was only partly understood;
//   - `Store.normalized` repairs what's left (see Models.swift) and `Config.clampValues` bounds every number;
//   - `ConfigFiles.backUp` keeps the original as config.json.bak-<date> before anything rewrites it.

/// Counts fields and list elements the decoder had to give up on while one config was being decoded.
enum DecodeIssues {
    private static let lock = NSLock()
    private static var count = 0

    static func note() { lock.lock(); count += 1; lock.unlock() }

    /// Runs `body` and says how many things in it couldn't be read.
    static func measure<T>(_ body: () -> T) -> (T, Int) {
        lock.lock(); count = 0; lock.unlock()
        let result = body()
        lock.lock(); let n = count; lock.unlock()
        return (result, n)
    }
}

/// Decodes any JSON value without looking at it, to step over an element that failed.
private struct AnyJSONSkip: Decodable {}

/// An array that skips the elements it can't decode (a widget kind from a newer version, a half-written item).
struct LossyArray<Element: Decodable>: Decodable {
    var elements: [Element] = []
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        while !c.isAtEnd {
            if let e = try? c.decode(Element.self) {
                elements.append(e)
            } else {
                DecodeIssues.note()
                // A failed decode doesn't advance the container; step over the value so the loop ends.
                if (try? c.decode(AnyJSONSkip.self)) == nil { break }
            }
        }
    }
}

extension KeyedDecodingContainer {
    /// The value for `key`, or `fallback` when it's missing, null or the wrong type or an unknown enum case.
    /// Only the last two count as damage.
    func lenient<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        do { return try decodeIfPresent(T.self, forKey: key) ?? fallback } catch { DecodeIssues.note(); return fallback }
    }

    /// An array whose unreadable elements are left out; `fallback` when the key is missing, null or not an array.
    func lossyArray<E: Decodable>(_ key: Key, _ fallback: [E]) -> [E] {
        guard contains(key), (try? decodeNil(forKey: key)) != true else { return fallback }
        if let wrapped = try? decode(LossyArray<E>.self, forKey: key) { return wrapped.elements }
        DecodeIssues.note()
        return fallback
    }
}

// MARK: - Result of loading

struct ConfigLoad {
    enum Outcome: Equatable {
        /// No file yet: a first run.
        case fresh
        /// Read as it was (older shapes included).
        case loaded
        /// Read, but parts were unreadable and were left out or replaced; the original is in a .bak file.
        case repaired
        /// Not usable at all (the reason); defaults are used and the original is in a .bak file.
        case replaced(String)
    }
    var config: Config
    /// The file on disk should be rewritten right away (the original is backed up first).
    var needsSave: Bool
    var outcome: Outcome
}

// MARK: - Files

enum ConfigFiles {
    /// A real config is a few KB; anything bigger than this is not ours and isn't read into memory.
    static let maxBytes = 32 * 1024 * 1024
    /// How many config.json.bak-* files to keep.
    static let keepBackups = 8

    private static func stamp(_ d: Date, time: Bool) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = time ? "yyyy-MM-dd'T'HHmmss" : "yyyy-MM-dd"
        return f.string(from: d)
    }

    /// Keeps `url` as `<name>.bak-<date>` next to it (`move` renames it instead of copying: for a file too big to copy).
    /// Returns the backup, or nil when it couldn't be made. An identical backup that already exists is reused, so
    /// starting the app again with the same unreadable file never piles up copies or pushes older ones out.
    @discardableResult
    static func backUp(_ url: URL, move: Bool = false, now: Date = Date()) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return nil }
        let dir = url.deletingLastPathComponent()
        let base = url.lastPathComponent + ".bak-"
        let mine = try? Data(contentsOf: url)
        let existing = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(base) && !isPinned($0, prefix: base) }
        if !move, let mine, let same = existing.first(where: { fm.contents(atPath: dir.appendingPathComponent($0).path) == mine }) {
            return dir.appendingPathComponent(same)
        }
        var dest = dir.appendingPathComponent(base + stamp(now, time: false))
        if fm.fileExists(atPath: dest.path) { dest = dir.appendingPathComponent(base + stamp(now, time: true)) }
        var n = 2
        while fm.fileExists(atPath: dest.path) { dest = dir.appendingPathComponent(base + stamp(now, time: true) + "-\(n)"); n += 1 }
        do {
            if move { try fm.moveItem(at: url, to: dest) } else { try fm.copyItem(at: url, to: dest) }
        } catch { return nil }
        prune(dir: dir, prefix: base, keeping: dest.lastPathComponent)
        return dest
    }

    /// A copy of a config that loaded fine, at most once a day (and none when it matches an existing backup), so even a
    /// bug or "Reset everything" can be undone by copying config.json.bak-<date> back.
    @discardableResult
    static func snapshotOncePerDay(_ url: URL, now: Date = Date()) -> URL? {
        let today = url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".bak-" + stamp(now, time: false))
        if FileManager.default.fileExists(atPath: today.path) { return nil }
        return backUp(url, now: now)
    }

    /// `config.json.bak-pre-<version>`: the first copy made once a new version runs, never pruned.
    private static func isPinned(_ name: String, prefix: String) -> Bool { name.hasPrefix(prefix + "pre-") }

    /// Keeps the config as the previous version left it, once per app version, as `<name>.bak-pre-<version>`. It is not
    /// counted among the dated backups and never pruned, so a bad migration can always be undone by hand.
    @discardableResult
    static func keepBeforeVersion(_ url: URL, version: String) -> URL? {
        let fm = FileManager.default
        let safe = String(version.unicodeScalars.map { $0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "." || $0 == "-" ? Character($0) : "_" })
        guard !safe.isEmpty, fm.fileExists(atPath: url.path) else { return nil }
        let dest = url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".bak-pre-" + safe)
        guard !fm.fileExists(atPath: dest.path) else { return nil }
        do { try fm.copyItem(at: url, to: dest) } catch { return nil }
        return dest
    }

    /// Which dated backups to delete: the oldest by the date in the file name (a copy keeps its source's modification
    /// time, so file times say nothing about when the backup was made), never `keeping` (the one just made) and never a
    /// pinned pre-version copy. Date-only names sort before the same day's timestamped ones, which sort before their -2, -3.
    static func pruneVictims(_ names: [String], prefix: String, keeping: String? = nil, keep: Int = keepBackups) -> [String] {
        let dated = names.filter { $0.hasPrefix(prefix) && !isPinned($0, prefix: prefix) }
        guard dated.count > keep else { return [] }
        let oldestFirst = dated.sorted { Array($0.dropFirst(prefix.count)).lexicographicallyPrecedes(Array($1.dropFirst(prefix.count))) }
        return Array(oldestFirst.filter { $0 != keeping }.prefix(dated.count - keep))
    }

    private static func prune(dir: URL, prefix: String, keeping: String? = nil) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        for n in pruneVictims(names, prefix: prefix, keeping: keeping) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(n)) }
    }

    /// Replaces the file atomically (a temp file next to it, then a rename: a crash or a full disk leaves the old one
    /// intact). Returns nil on success, else what to tell the person.
    static func write(_ data: Data, to url: URL) -> String? {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return nil
        } catch {
            return describe(error, folder: url.deletingLastPathComponent())
        }
    }

    static func describe(_ error: Error, folder: URL) -> String {
        let ns = error as NSError
        var posix = 0
        if ns.domain == NSPOSIXErrorDomain {
            posix = ns.code
        } else if let under = ns.userInfo[NSUnderlyingErrorKey] as? NSError, under.domain == NSPOSIXErrorDomain {
            posix = under.code
        }
        if ns.code == NSFileWriteOutOfSpaceError || posix == Int(ENOSPC) || posix == Int(EDQUOT) {
            return "The disk is full, so DockDock can't save your settings."
        }
        if ns.code == NSFileWriteNoPermissionError || ns.code == NSFileWriteVolumeReadOnlyError
            || posix == Int(EACCES) || posix == Int(EPERM) || posix == Int(EROFS) {
            return "DockDock can't write to its settings folder (\(folder.path))."
        }
        return "DockDock couldn't save your settings: \(error.localizedDescription)"
    }
}

// MARK: - Repairs: unique ids and number ranges

private func clampNumber(_ x: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
    x.isFinite ? min(range.upperBound, max(range.lowerBound, x)) : fallback
}

private func cleanedName(_ s: String, _ fallback: String) -> String {
    let t = s.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    return t.isEmpty ? fallback : String(t.prefix(60))
}

extension DockConfig {
    /// Every number inside what Settings offers (a little wider), so nothing downstream sees NaN, infinity, zero or
    /// negative sizes. Values already in range are left exactly as they are.
    mutating func clampValues() {
        name = cleanedName(name, "Dock")
        distance = clampNumber(distance, 0...200, 6)
        showDelay = clampNumber(showDelay, 0...10, 0)
        hideDelay = clampNumber(hideDelay, 0...10, 0.35)
        triggerSize = clampNumber(triggerSize, 1...200, 3)
        iconSize = clampNumber(iconSize, 16...200, 50)
        spacing = clampNumber(spacing, 0...60, 6)
        magnifiedSize = clampNumber(magnifiedSize, 16...400, 76)
        waveWidth = clampNumber(waveWidth, 0.5...10, 2.7)
        hoverSpeed = clampNumber(hoverSpeed, 0.1...10, 1)
        showAnimationSpeed = clampNumber(showAnimationSpeed, 0.1...10, 1)
        floatPositions = floatPositions.reduce(into: [:]) { out, kv in
            out[kv.key] = FloatPos(x: clampNumber(kv.value.x, 0...1, 0.5), y: clampNumber(kv.value.y, 0...1, 0.12))
        }
        theme = ThemeLibrary.clamped(theme)
    }
}

extension DockSettings {
    mutating func clampValues() {
        windowPreviewDelay = clampNumber(windowPreviewDelay, 0...30, 1)
        // A shortcut that RegisterEventHotKey can't take (a negative key code would trap converting to UInt32).
        let s = keyboardShortcut
        let known = controlKey | optionKey | shiftKey | cmdKey
        if !(0...127).contains(s.keyCode) || s.modifiers < 0 || s.modifiers & ~known != 0 || !s.isValid || s.key.count > 8 {
            keyboardShortcut = .default
        }
        customThemes = customThemes.map(ThemeLibrary.clamped)
    }
}

extension Config {
    /// New random ids where a dock, profile or item reuses one: items are found by id across all profiles, so a
    /// duplicate would edit or delete the wrong one.
    mutating func makeIDsUnique() {
        var docksSeen = Set<UUID>()
        for i in docks.indices where !docksSeen.insert(docks[i].id).inserted { docks[i].id = UUID(); docksSeen.insert(docks[i].id) }
        var profilesSeen = Set<UUID>()
        var itemsSeen = Set<UUID>()
        for p in profiles.indices {
            if !profilesSeen.insert(profiles[p].id).inserted { profiles[p].id = UUID(); profilesSeen.insert(profiles[p].id) }
            for i in profiles[p].items.indices where !itemsSeen.insert(profiles[p].items[i].id).inserted {
                profiles[p].items[i].id = UUID()
                itemsSeen.insert(profiles[p].items[i].id)
            }
        }
    }

    mutating func clampValues() {
        for i in docks.indices { docks[i].clampValues() }
        for i in profiles.indices { profiles[i].name = cleanedName(profiles[i].name, "Profile") }
        settings.clampValues()
    }
}
