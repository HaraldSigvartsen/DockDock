import AppKit
import SwiftUI

// New widgets, part 3 (toggles and small tools, no permissions): Hidden Files, Desktop Icons, Dice & Coin, Generators,
// Text Tools. Nothing here runs in the background; every action happens on a click.

// MARK: - 13/14. Finder toggles (Hidden Files, Desktop Icons)

enum NWFinderPrefs {
    /// Preference values show up as Bool, number or "YES"/"TRUE" strings depending on who wrote them.
    static func truthy(_ v: Any?) -> Bool? {
        if let b = v as? Bool { return b }
        if let n = v as? NSNumber { return n.boolValue }
        if let s = (v as? String)?.lowercased() { return ["yes", "true", "1"].contains(s) ? true : (["no", "false", "0"].contains(s) ? false : nil) }
        return nil
    }

    struct Toggle {
        let key: String
        let onByDefault: Bool
    }

    static let hiddenFiles = Toggle(key: "AppleShowAllFiles", onByDefault: false)
    static let desktopIcons = Toggle(key: "CreateDesktop", onByDefault: true)

    static func isOn(_ t: Toggle) -> Bool {
        CFPreferencesAppSynchronize("com.apple.finder" as CFString)
        return truthy(CFPreferencesCopyAppValue(t.key as CFString, "com.apple.finder" as CFString)) ?? t.onByDefault
    }

    /// The command that writes the new value (Finder has to restart to pick it up).
    static func writeArguments(_ t: Toggle, on: Bool) -> [String] { ["write", "com.apple.finder", t.key, "-bool", on ? "true" : "false"] }
}

final class NWFinderToggleModel: ObservableObject {
    static let shared = NWFinderToggleModel()
    @Published private(set) var on: [String: Bool] = [:]
    @Published private(set) var busy: Set<String> = []
    private init() {}

    func refresh(_ t: NWFinderPrefs.Toggle) { on[t.key] = NWFinderPrefs.isOn(t) }

    /// Reads the current value at click time, so a change made elsewhere (⇧⌘. in Finder) isn't flipped back by mistake.
    func toggle(_ t: NWFinderPrefs.Toggle) {
        guard !busy.contains(t.key) else { return }
        let new = !NWFinderPrefs.isOn(t)
        busy.insert(t.key)
        NW.run("/usr/bin/defaults", NWFinderPrefs.writeArguments(t, on: new)) { _, _ in
            NW.run("/usr/bin/killall", ["Finder"]) { _, _ in
                self.on[t.key] = new
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.busy.remove(t.key) }
            }
        }
    }
}

struct NWFinderToggleTile: View {
    let ctx: WidgetContext
    let toggle: NWFinderPrefs.Toggle
    let symbolOn: String
    let symbolOff: String
    let name: String
    @ObservedObject var m = NWFinderToggleModel.shared

    var body: some View {
        let s = ctx.size
        let on = ctx.interactive ? (m.on[toggle.key] ?? toggle.onByDefault) : true
        let busy = ctx.interactive && m.busy.contains(toggle.key)
        VStack(spacing: s * 0.04) {
            Image(systemName: on ? symbolOn : symbolOff).font(.system(size: s * 0.32, weight: .medium))
                .foregroundStyle(on ? ctx.accent : Color.secondary)
            Text(busy ? "Finder…" : (on ? "Shown" : "Hidden")).font(.system(size: s * 0.13, weight: .semibold)).foregroundStyle(.secondary)
        }
        .nwTile(ctx)
        .nwLifecycle(ctx, start: { m.refresh(toggle) }, stop: {})
        .onTapGesture { if ctx.interactive { m.toggle(toggle) } }
        .help("\(name): \(on ? "shown" : "hidden"). Click to switch (Finder restarts).")
    }
}

struct HiddenFilesWidget: View {
    let ctx: WidgetContext
    var body: some View {
        NWFinderToggleTile(ctx: ctx, toggle: NWFinderPrefs.hiddenFiles, symbolOn: "eye", symbolOff: "eye.slash", name: "Hidden files")
    }
}

struct DesktopIconsWidget: View {
    let ctx: WidgetContext
    var body: some View {
        NWFinderToggleTile(ctx: ctx, toggle: NWFinderPrefs.desktopIcons, symbolOn: "menubar.dock.rectangle", symbolOff: "rectangle.dashed",
                           name: "Desktop icons")
    }
}

struct HiddenFilesWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Show or Hide Hidden Files (restarts Finder)") { NWFinderToggleModel.shared.toggle(NWFinderPrefs.hiddenFiles) }
    }
}

struct DesktopIconsWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Show or Hide Desktop Icons (restarts Finder)") { NWFinderToggleModel.shared.toggle(NWFinderPrefs.desktopIcons) }
    }
}

// MARK: - 15. Dice & Coin

struct NWDiceSpec: Equatable {
    var count: Int
    var sides: Int
    var modifier: Int

    var text: String { "\(count == 1 ? "" : "\(count)")d\(sides)" + (modifier == 0 ? "" : (modifier > 0 ? "+\(modifier)" : "\(modifier)")) }
}

struct NWRoll: Equatable, Identifiable {
    let id = UUID()
    let label: String
    let rolls: [Int]
    let total: Int
    let isCoin: Bool

    static func == (a: NWRoll, b: NWRoll) -> Bool { a.id == b.id }
}

enum NWDice {
    static let maxCount = 50
    static let maxSides = 1000

    /// "d6", "2d8", "3d6+2", "d20-1", with spaces and capital D allowed. Anything out of range is nil.
    static func parse(_ text: String) -> NWDiceSpec? {
        let t = text.lowercased().replacingOccurrences(of: " ", with: "")
        guard let d = t.firstIndex(of: "d") else { return nil }
        let countText = String(t[..<d])
        var rest = String(t[t.index(after: d)...])
        var mod = 0
        if let sign = rest.firstIndex(where: { $0 == "+" || $0 == "-" }) {
            guard let m = Int(rest[sign...].replacingOccurrences(of: "+", with: "")), abs(m) <= 1000 else { return nil }
            mod = m
            rest = String(rest[..<sign])
        }
        guard let sides = Int(rest), let count = countText.isEmpty ? 1 : Int(countText),
              (1...maxCount).contains(count), (2...maxSides).contains(sides) else { return nil }
        return NWDiceSpec(count: count, sides: sides, modifier: mod)
    }

    static func roll<G: RandomNumberGenerator>(_ spec: NWDiceSpec, using g: inout G) -> NWRoll {
        let rolls = (0..<spec.count).map { _ in Int.random(in: 1...spec.sides, using: &g) }
        return NWRoll(label: spec.text, rolls: rolls, total: rolls.reduce(0, +) + spec.modifier, isCoin: false)
    }

    static func flip<G: RandomNumberGenerator>(using g: inout G) -> NWRoll {
        let heads = Bool.random(using: &g)
        return NWRoll(label: "Coin", rolls: [heads ? 1 : 0], total: heads ? 1 : 0, isCoin: true)
    }

    static func display(_ r: NWRoll) -> String { r.isCoin ? (r.total == 1 ? "Heads" : "Tails") : "\(r.total)" }

    /// "3d6+2 = 4 + 1 + 6 + 2 = 13"
    static func detail(_ r: NWRoll, modifier: Int = 0) -> String {
        if r.isCoin || r.rolls.count == 1 && modifier == 0 { return r.label + " = " + display(r) }
        let parts = r.rolls.map(String.init) + (modifier == 0 ? [] : [String(modifier)])
        return "\(r.label) = " + parts.joined(separator: " + ").replacingOccurrences(of: "+ -", with: "- ") + " = \(r.total)"
    }

    static let presets = ["d4", "d6", "d8", "d10", "d12", "d20", "d100", "2d6"]
}

final class NWDiceModel: ObservableObject {
    static let shared = NWDiceModel()
    @Published private(set) var last: [UUID: NWRoll] = [:]
    @Published private(set) var history: [UUID: [NWRoll]] = [:]
    @Published var custom: [UUID: String] = [:]
    private init() {}

    func roll(_ id: UUID, spec text: String) {
        var g = SystemRandomNumberGenerator()
        let r: NWRoll
        if text == "coin" { r = NWDice.flip(using: &g) } else if let spec = NWDice.parse(text) { r = NWDice.roll(spec, using: &g) } else { return }
        last[id] = r
        history[id] = Array(([r] + (history[id] ?? [])).prefix(8))
    }

    func forget(_ id: UUID) { last[id] = nil; history[id] = nil; custom[id] = nil }
}

struct DiceWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWDiceModel.shared

    var body: some View {
        let s = ctx.size
        let spec = ctx.config["dice"] ?? "d6"
        let roll = ctx.interactive ? m.last[ctx.item.id] : NWRoll(label: "2d6", rolls: [4, 3], total: 7, isCoin: false)
        VStack(spacing: s * 0.03) {
            if let r = roll {
                Text(NWDice.display(r)).font(.system(size: s * (r.isCoin ? 0.22 : 0.34), weight: .bold, design: .rounded)).monospacedDigit()
                Text(r.label).font(.system(size: s * 0.13, weight: .medium)).foregroundStyle(.secondary)
            } else {
                Image(systemName: spec == "coin" ? "circle.circle" : "dice").font(.system(size: s * 0.32, weight: .medium)).foregroundStyle(ctx.accent)
                Text(spec == "coin" ? "Coin" : spec).font(.system(size: s * 0.13, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.5)
        .nwTile(ctx)
        .onTapGesture { if ctx.interactive { m.roll(ctx.item.id, spec: spec) } }
        .help("Click to roll \(spec == "coin" ? "a coin" : spec). Right-click to change the dice.")
    }
}

struct DiceWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Roll") { NWDiceModel.shared.roll(ctx.item.id, spec: ctx.config["dice"] ?? "d6") }
        Button("More Dice…") { ctx.openPopover() }
        Menu("Dice") {
            ForEach(NWDice.presets + ["coin"], id: \.self) { p in
                Button(p == "coin" ? "Coin" : p) { ctx.setConfig("dice", p) }
            }
        }
    }
}

struct DiceWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWDiceModel.shared

    var body: some View {
        let id = ctx.item.id
        let current = ctx.config["dice"] ?? "d6"
        VStack(alignment: .leading, spacing: 10) {
            nwPopoverHeader("Dice & Coin", symbol: "dice")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(NWDice.presets + ["coin"], id: \.self) { p in
                    Button {
                        ctx.setConfig("dice", p)
                        m.roll(id, spec: p)
                    } label: {
                        Text(p == "coin" ? "Coin" : p).font(.system(size: 12, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity, minHeight: 28).mwRow(highlight: p == current).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                TextField("3d6+2", text: Binding(get: { m.custom[id] ?? "" }, set: { m.custom[id] = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { rollCustom() }
                Button("Roll") { rollCustom() }.disabled(NWDice.parse(m.custom[id] ?? "") == nil)
            }
            if let r = m.last[id] {
                Text(NWDice.detail(r, modifier: NWDice.parse(r.label)?.modifier ?? 0))
                    .font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(2)
            }
            let older = (m.history[id] ?? []).dropFirst()
            if !older.isEmpty {
                Text(older.map { NWDice.display($0) }.joined(separator: "  ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .nwPopover()
    }

    private func rollCustom() {
        let id = ctx.item.id
        guard let text = m.custom[id], let spec = NWDice.parse(text) else { return }
        ctx.setConfig("dice", spec.text)
        m.roll(id, spec: spec.text)
    }
}

// MARK: - 16. Generators (UUID, password, lorem ipsum, Unix time)

enum NWGen {
    static let lowercase = Array("abcdefghijkmnopqrstuvwxyz")   // no l: easy to confuse with 1 and I
    static let uppercase = Array("ABCDEFGHJKLMNPQRSTUVWXYZ")    // no I or O
    static let digits = Array("23456789")                        // no 0, 1
    static let symbols = Array("!@#$%^&*-_=+?")

    static func password<G: RandomNumberGenerator>(length: Int, symbols useSymbols: Bool, using g: inout G) -> String {
        let n = min(64, max(4, length))
        let groups: [[Character]] = [lowercase, uppercase, digits] + (useSymbols ? [symbols] : [])
        let pool = groups.flatMap { $0 }
        // One of each kind first, so a short password still has every class; then shuffle.
        var chars = groups.map { $0.randomElement(using: &g)! }
        while chars.count < n { chars.append(pool.randomElement(using: &g)!) }
        chars.shuffle(using: &g)
        return String(chars)
    }

    static func entropyBits(length: Int, symbols useSymbols: Bool) -> Int {
        let pool = lowercase.count + uppercase.count + digits.count + (useSymbols ? symbols.count : 0)
        return Int((Double(min(64, max(4, length))) * log2(Double(pool))).rounded(.down))
    }

    static let words = ("lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna "
        + "aliqua enim ad minim veniam quis nostrud exercitation ullamco laboris nisi aliquip ex ea commodo consequat duis aute irure "
        + "in reprehenderit voluptate velit esse cillum fugiat nulla pariatur excepteur sint occaecat cupidatat non proident sunt culpa "
        + "qui officia deserunt mollit anim id est laborum").split(separator: " ").map(String.init)

    /// `count` words of lorem ipsum, starting with the classic opening, sentences capitalised and ending in full stops.
    static func lorem<G: RandomNumberGenerator>(words count: Int, using g: inout G) -> String {
        let n = min(500, max(1, count))
        var out: [String] = []
        var sentenceLeft = 0
        for i in 0..<n {
            var w = i < 5 ? words[i] : words.randomElement(using: &g)!
            if sentenceLeft == 0 {
                sentenceLeft = Int.random(in: 6...12, using: &g)
                w = w.prefix(1).uppercased() + w.dropFirst()
            }
            sentenceLeft -= 1
            if sentenceLeft == 0 || i == n - 1 { w += "." }
            out.append(w)
        }
        return out.joined(separator: " ")
    }

    struct Kind: Identifiable {
        let id: String
        let title: String
        let symbol: String
    }

    static let kinds = [Kind(id: "uuid", title: "UUID", symbol: "number.square"), Kind(id: "password", title: "Password", symbol: "key"),
                        Kind(id: "lorem", title: "Lorem ipsum", symbol: "text.alignleft"), Kind(id: "unix", title: "Unix time", symbol: "clock")]

    static func value(_ kind: String, passwordLength: Int, symbols: Bool, loremWords: Int, now: Date = Date()) -> String {
        var g = SystemRandomNumberGenerator()
        switch kind {
        case "password": return password(length: passwordLength, symbols: symbols, using: &g)
        case "lorem": return lorem(words: loremWords, using: &g)
        case "unix": return String(Int(now.timeIntervalSince1970))
        default: return UUID().uuidString
        }
    }
}

extension NW {
    /// Copies a secret so well-behaved clipboard managers (and our own Clipboard widget) don't keep it in their history.
    static func copySecret(_ s: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.declareTypes([.string, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")], owner: nil)
        pb.setString(s, forType: .string)
        pb.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
    }
}

final class NWGeneratorModel: ObservableObject {
    static let shared = NWGeneratorModel()
    @Published private(set) var copied: UUID?
    @Published private(set) var preview: [String: String] = [:]
    private init() {}

    func settings(_ ctx: WidgetContext) -> (kind: String, length: Int, symbols: Bool, words: Int) {
        (ctx.config["kind"] ?? "uuid", min(64, max(8, Int(ctx.config["pwlen"] ?? "") ?? 20)), ctx.config["symbols"] != "0",
         min(200, max(5, Int(ctx.config["words"] ?? "") ?? 30)))   // the steppers' ranges: a hand-edited config can't ask for a negative or endless length
    }

    func make(_ ctx: WidgetContext, kind: String) -> String {
        let s = settings(ctx)
        return NWGen.value(kind, passwordLength: s.length, symbols: s.symbols, loremWords: s.words)
    }

    func copy(_ ctx: WidgetContext, kind: String) {
        let v = make(ctx, kind: kind)
        if kind == "password" { NW.copySecret(v) } else { NW.copy(v) }
        copied = ctx.item.id
        let id = ctx.item.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if self.copied == id { self.copied = nil } }
    }

    func refreshPreviews(_ ctx: WidgetContext) {
        preview = Dictionary(NWGen.kinds.map { ($0.id, make(ctx, kind: $0.id)) }, uniquingKeysWith: { first, _ in first })
    }
}

struct GeneratorWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWGeneratorModel.shared

    var body: some View {
        let s = ctx.size
        let kind = NWGen.kinds.first { $0.id == (ctx.config["kind"] ?? "uuid") } ?? NWGen.kinds[0]
        let done = ctx.interactive && m.copied == ctx.item.id
        VStack(spacing: s * 0.04) {
            Image(systemName: done ? "checkmark" : kind.symbol).font(.system(size: s * 0.3, weight: .medium)).foregroundStyle(done ? Color.green : ctx.accent)
            Text(done ? "Copied" : kind.title).font(.system(size: s * 0.14, weight: .semibold, design: .rounded))
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .nwTile(ctx)
        .onTapGesture { if ctx.interactive { m.copy(ctx, kind: kind.id) } }
        .help("Click to copy a new \(kind.title). Right-click for the other kinds.")
    }
}

struct GeneratorWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        Button("Options…") { ctx.openPopover() }
        Menu("Kind") {
            ForEach(NWGen.kinds) { k in Button(k.title) { ctx.setConfig("kind", k.id) } }
        }
    }
}

struct GeneratorWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWGeneratorModel.shared

    var body: some View {
        let s = m.settings(ctx)
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Generators", symbol: "wand.and.stars") { if ctx.interactive { m.refreshPreviews(ctx) } }
            ForEach(NWGen.kinds) { k in
                Button { ctx.setConfig("kind", k.id); m.copy(ctx, kind: k.id); m.refreshPreviews(ctx) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: k.symbol).frame(width: 18).foregroundStyle(ctx.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(k.title).font(.system(size: 12, weight: .semibold))
                            Text(k.id == "password" ? "••••••••  (click to copy)" : (m.preview[k.id] ?? "…"))
                                .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        Image(systemName: m.copied == ctx.item.id && s.kind == k.id ? "checkmark" : "doc.on.doc").font(.system(size: 10)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6).mwRow(highlight: s.kind == k.id).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Divider()
            Stepper("Password length: \(s.length)", value: Binding(get: { s.length }, set: { ctx.setConfig("pwlen", String($0)) }), in: 8...64, step: 2)
                .font(.system(size: 12))
            Toggle("Symbols in passwords", isOn: Binding(get: { s.symbols }, set: { ctx.setConfig("symbols", $0 ? nil : "0") }))
                .font(.system(size: 12))
            Text("About \(NWGen.entropyBits(length: s.length, symbols: s.symbols)) bits of randomness. Passwords stay out of clipboard history.")
                .font(.caption).foregroundStyle(.tertiary)
            Stepper("Lorem words: \(s.words)", value: Binding(get: { s.words }, set: { ctx.setConfig("words", String($0)) }), in: 5...200, step: 5)
                .font(.system(size: 12))
        }
        .nwPopover(width: 340)
        .onAppear { if ctx.interactive { m.refreshPreviews(ctx) } }
    }
}

// MARK: - 17. Text Tools (transform the clipboard)

enum NWText {
    struct Tool: Identifiable {
        let id: String
        let title: String
        let symbol: String
    }

    static let tools = [Tool(id: "plain", title: "Plain text", symbol: "textformat"), Tool(id: "upper", title: "UPPERCASE", symbol: "textformat.size.larger"),
                        Tool(id: "lower", title: "lowercase", symbol: "textformat.size.smaller"), Tool(id: "title", title: "Title Case", symbol: "textformat.abc"),
                        Tool(id: "trim", title: "Trim spaces", symbol: "scissors"), Tool(id: "sort", title: "Sort lines", symbol: "arrow.up.arrow.down"),
                        Tool(id: "unique", title: "Remove duplicate lines", symbol: "rectangle.stack.badge.minus"), Tool(id: "slug", title: "URL slug", symbol: "link")]

    static func transform(_ id: String, _ text: String) -> String {
        switch id {
        case "upper": return text.uppercased()
        case "lower": return text.lowercased()
        case "title": return text.lowercased().capitalized
        case "trim":
            // Trailing spaces per line, runs of blank lines, and the ends of the text.
            let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            var out: [String] = []
            for l in lines where !(l.isEmpty && out.last?.isEmpty == true) { out.append(l) }
            return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        case "sort": return text.components(separatedBy: "\n").sorted { $0.localizedStandardCompare($1) == .orderedAscending }.joined(separator: "\n")
        case "unique":
            var seen = Set<String>()
            return text.components(separatedBy: "\n").filter { seen.insert($0).inserted }.joined(separator: "\n")
        case "slug":
            let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
            let parts = folded.split { !($0.isLetter || $0.isNumber) }
            return parts.joined(separator: "-")
        default: return text
        }
    }

    static func stats(_ text: String) -> (chars: Int, words: Int, lines: Int) {
        (text.count, text.split { $0.isWhitespace || $0.isNewline }.count, text.isEmpty ? 0 : text.components(separatedBy: .newlines).count)
    }
}

final class NWTextModel: ObservableObject {
    static let shared = NWTextModel()
    @Published private(set) var text: String?
    @Published private(set) var done: String?
    private init() {}

    /// Reads the clipboard only when the popover opens or a tool is used, never in the background.
    func load() { text = NSPasteboard.general.string(forType: .string) }

    func apply(_ tool: NWText.Tool) {
        guard let t = NSPasteboard.general.string(forType: .string) else { text = nil; return }
        NW.copy(NWText.transform(tool.id, t))
        text = NSPasteboard.general.string(forType: .string)
        done = tool.title
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if self.done == tool.title { self.done = nil } }
    }
}

struct TextToolsWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWTextModel.shared

    var body: some View {
        let s = ctx.size
        VStack(spacing: s * 0.04) {
            Image(systemName: m.done != nil && ctx.interactive ? "checkmark" : "textformat").font(.system(size: s * 0.3, weight: .medium))
                .foregroundStyle(m.done != nil && ctx.interactive ? Color.green : ctx.accent)
            Text(m.done != nil && ctx.interactive ? "Done" : "Text").font(.system(size: s * 0.14, weight: .semibold, design: .rounded))
        }
        .nwTile(ctx)
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
        .help("Change the text on the clipboard: plain text, case, sort lines…")
    }
}

struct TextToolsWidgetMenu: View {
    let ctx: WidgetContext
    var body: some View {
        ForEach(NWText.tools) { t in Button(t.title) { NWTextModel.shared.apply(t) } }
    }
}

struct TextToolsWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = NWTextModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            nwPopoverHeader("Text Tools", symbol: "textformat") { if ctx.interactive { m.load() } }
            if let t = m.text, !t.isEmpty {
                let st = NWText.stats(t)
                Text(String(t.prefix(140))).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).lineLimit(3)
                Text("\(st.chars) characters, \(st.words) words, \(st.lines) lines").font(.caption).foregroundStyle(.tertiary)
                ForEach(NWText.tools) { tool in
                    nwAction(m.done == tool.title ? "Done: \(tool.title)" : tool.title, symbol: tool.symbol) { if ctx.interactive { m.apply(tool) } }
                }
                Text("The result replaces what's on the clipboard.").font(.caption).foregroundStyle(.tertiary)
            } else {
                Text("Copy some text first. These tools change what's on the clipboard.").foregroundStyle(.secondary)
            }
        }
        .nwPopover()
        .onAppear { if ctx.interactive { m.load() } }
    }
}
