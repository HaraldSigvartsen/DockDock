import AppKit
import CoreImage
import EventKit
import Network
import SwiftUI
import UniformTypeIdentifiers

// Everyday helpers seen in widget panels and menu-bar tools:
//   - Calculator      – a quick calculator with a keypad (Dashboard / Windows widgets)
//   - Snippets        – saved text you copy with one click (TextExpander-style, copy only)
//   - QR Code         – turn a link or text into a QR code to scan with a phone
//   - Internet Speed  – online status plus a speed test with macOS's own networkQuality tool
// plus `MeetingLink`, which finds the Teams / Zoom / Meet link in a calendar event for the Next Meeting widget.

/// Gregorian for written-out dates: the app's ISO-8601 calendar puts the year first ("2026 December 6").
fileprivate let ewCalendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.locale = appLocale
    c.timeZone = .autoupdatingCurrent
    return c
}()

// MARK: - 1. Calculator

enum EWCalc {
    enum Tok: Equatable { case num(Double), op(Character), lp, rp, pct, ident(String) }

    /// Accepts 1.5 and 1,5; "1,000,000" and "1.000.000" (more than one separator) are thousands.
    static func number(_ raw: String) -> Double? {
        let dots = raw.filter { $0 == "." }.count, commas = raw.filter { $0 == "," }.count
        var s = raw
        if dots > 0 && commas > 0 {
            // Both: the last one is the decimal point.
            let lastDot = raw.lastIndex(of: ".")!, lastComma = raw.lastIndex(of: ",")!
            let (group, dec): (Character, Character) = lastDot > lastComma ? (",", ".") : (".", ",")
            s = String(raw.filter { $0 != group }.map { $0 == dec ? "." : $0 })
        } else if commas > 1 || dots > 1 {
            s = raw.filter { $0 != "," && $0 != "." }
        } else {
            s = raw.replacingOccurrences(of: ",", with: ".")
        }
        return Double(s)
    }

    static func tokenize(_ input: String) -> [Tok]? {
        var toks: [Tok] = []
        let chars = Array(input)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace { i += 1; continue }
            if (c.isASCII && c.isNumber) || c == "." || c == "," {
                var j = i
                while j < chars.count, (chars[j].isASCII && chars[j].isNumber) || chars[j] == "." || chars[j] == "," { j += 1 }
                guard let v = number(String(chars[i..<j])) else { return nil }
                toks.append(.num(v)); i = j; continue
            }
            if c.isLetter || c == "√" || c == "π" {
                if c == "√" || c == "π" { toks.append(.ident(String(c))); i += 1; continue }
                var j = i
                while j < chars.count, chars[j].isLetter { j += 1 }
                toks.append(.ident(String(chars[i..<j]).lowercased())); i = j; continue
            }
            switch c {
            case "+": toks.append(.op("+"))
            case "-", "−", "–": toks.append(.op("-"))
            case "*", "×", "·": toks.append(.op("*"))
            case "/", "÷", ":": toks.append(.op("/"))
            case "^": toks.append(.op("^"))
            case "%": toks.append(.pct)
            case "(": toks.append(.lp)
            case ")": toks.append(.rp)
            case "=" where toks.isEmpty: break
            default: return nil
            }
            i += 1
        }
        return toks
    }

    private struct Parser {
        let t: [Tok]
        var i = 0
        var peek: Tok? { i < t.count ? t[i] : nil }

        // expression := term (('+'|'-') term)*   — "200 + 15%" means 200 plus 15 % of 200
        mutating func expression() -> Double? {
            guard var lhs = term()?.0 else { return nil }
            while case .op(let o)? = peek, o == "+" || o == "-" {
                i += 1
                guard let (rhs, pct) = term() else { return nil }
                let r = pct ? lhs * rhs : rhs
                lhs = o == "+" ? lhs + r : lhs - r
            }
            return lhs
        }

        // term := unary (('*'|'/') unary)*
        mutating func term() -> (Double, Bool)? {
            guard var (lhs, pct) = unary() else { return nil }
            while case .op(let o)? = peek, o == "*" || o == "/" {
                i += 1
                guard let (rhs, _) = unary() else { return nil }
                lhs = o == "*" ? lhs * rhs : lhs / rhs
                pct = false
            }
            return (lhs, pct)
        }

        // unary := ('-'|'+') unary | power
        mutating func unary() -> (Double, Bool)? {
            if case .op(let o)? = peek, o == "-" || o == "+" {
                i += 1
                guard let (v, pct) = unary() else { return nil }
                return (o == "-" ? -v : v, pct)
            }
            return power()
        }

        // power := postfix ('^' unary)?   (right-associative: 2^3^2 = 2^9)
        mutating func power() -> (Double, Bool)? {
            guard let (base, pct) = postfix() else { return nil }
            if case .op("^")? = peek {
                i += 1
                guard let (exp, _) = unary() else { return nil }
                return (pow(base, exp), false)
            }
            return (base, pct)
        }

        // postfix := primary '%'?
        mutating func postfix() -> (Double, Bool)? {
            guard let v = primary() else { return nil }
            if peek == .pct { i += 1; return (v / 100, true) }
            return (v, false)
        }

        mutating func primary() -> Double? {
            switch peek {
            case .num(let v)?: i += 1; return v
            case .lp?:
                i += 1
                guard let v = expression(), peek == .rp else { return nil }
                i += 1
                return v
            case .ident(let name)?:
                i += 1
                switch name {
                case "pi", "π": return .pi
                case "sqrt", "√", "rot":
                    guard let (v, _) = postfix() else { return nil }
                    return v.squareRoot()
                default: return nil
                }
            default: return nil
            }
        }
    }

    /// Longest expression we parse: the parser is recursive, so a pasted wall of "((((" or "----" must not run the
    /// stack out (that would crash the whole dock).
    static let maxLength = 400

    static func evaluate(_ input: String) -> Double? {
        guard input.count <= maxLength, let toks = tokenize(input), !toks.isEmpty, toks.count <= maxLength else { return nil }
        var p = Parser(t: toks)
        guard let v = p.expression(), p.i == toks.count, v.isFinite else { return nil }
        return v
    }

    private static let display: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = appLocale
        f.numberStyle = .decimal
        f.maximumFractionDigits = 10
        return f
    }()

    private static let plain: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = appLocale
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.maximumFractionDigits = 10
        return f
    }()

    /// "1,234.5" for showing; `grouped: false` gives "1234.5" for copying.
    static func format(_ v: Double, grouped: Bool = true) -> String {
        let a = abs(v)
        if a != 0 && (a >= 1e15 || a < 1e-9) { return String(format: "%.6g", v) }
        let r = (v * 1e10).rounded() / 1e10
        return (grouped ? display : plain).string(from: NSNumber(value: r == 0 ? 0 : r)) ?? String(v)
    }
}

final class EWCalcModel: ObservableObject {
    static let shared = EWCalcModel()
    struct Line: Identifiable, Equatable { let id = UUID(); let expr: String; let result: Double }
    @Published var input: [UUID: String] = [:]
    @Published private(set) var history: [UUID: [Line]] = [:]
    @Published var copied: UUID?

    func text(_ id: UUID) -> String { input[id] ?? "" }

    func press(_ key: String, _ id: UUID) {
        var t = text(id)
        switch key {
        case "C": t = ""
        case "⌫": if !t.isEmpty { t.removeLast() }
        case "=": commit(id); return
        default: t += key
        }
        input[id] = t
    }

    func commit(_ id: UUID) {
        let t = text(id).trimmingCharacters(in: .whitespaces)
        guard let v = EWCalc.evaluate(t) else { NSSound.beep(); return }
        if EWCalc.format(v, grouped: false) != t {
            history[id, default: []].insert(Line(expr: t, result: v), at: 0)
            if history[id]!.count > 6 { history[id]!.removeLast() }
        }
        input[id] = EWCalc.format(v, grouped: false)
    }

    func copy(_ v: Double, _ id: UUID) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(EWCalc.format(v, grouped: false), forType: .string)
        copied = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in if self?.copied == id { self?.copied = nil } }
    }

    func lastResult(_ id: UUID) -> Double? { history[id]?.first?.result }
}

struct CalculatorWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = EWCalcModel.shared

    var body: some View {
        let s = ctx.size
        let last = ctx.interactive ? m.lastResult(ctx.item.id) : 42
        Group {
            if let last {
                VStack(spacing: s * 0.02) {
                    Image(systemName: "equal").font(.system(size: s * 0.15, weight: .bold)).foregroundStyle(ctx.accent)
                    Text(EWCalc.format(last))
                        .font(.system(size: s * 0.26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.4)
                        .padding(.horizontal, s * 0.08)
                }
                .tile(width: s, height: s, enabled: ctx.tiles)
            } else {
                CWFace(ctx: ctx, symbol: "plus.forwardslash.minus", label: "Calculator")
            }
        }
        .onTapGesture { if ctx.interactive { ctx.openPopover() } }
    }
}

struct CalculatorWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = EWCalcModel.shared
    var body: some View {
        if let v = m.lastResult(ctx.item.id) {
            Button("Copy \(EWCalc.format(v))") { m.copy(v, ctx.item.id) }
        }
        Button("Open Calculator App") { openApp("/System/Applications/Calculator.app") }
    }
}

struct CalculatorWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = EWCalcModel.shared
    private let keys: [[String]] = [["C", "(", ")", "÷"], ["7", "8", "9", "×"], ["4", "5", "6", "−"], ["1", "2", "3", "+"], ["⌫", "0", ".", "="]]

    var body: some View {
        let id = ctx.item.id
        let text = m.text(id)
        let value = EWCalc.evaluate(text)
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .trailing, spacing: 2) {
                TextField("2 + 2 × 10%", text: Binding(get: { m.text(id) }, set: { m.input[id] = $0 }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, design: .rounded))
                    .multilineTextAlignment(.trailing)
                    .onSubmit { m.commit(id) }
                HStack {
                    if let value {
                        Button { m.copy(value, id) } label: {
                            Label(m.copied == id ? "Copied" : "Copy", systemImage: m.copied == id ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(value.map { "= " + EWCalc.format($0) } ?? (text.isEmpty ? " " : "…"))
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.4)
                        .textSelection(.enabled)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))

            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(keys, id: \.self) { row in
                    GridRow {
                        ForEach(row, id: \.self) { k in key(k) }
                    }
                }
            }

            if let lines = m.history[id], !lines.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(lines) { l in
                        Button { m.input[id] = EWCalc.format(l.result, grouped: false) } label: {
                            HStack {
                                Text(l.expr).foregroundStyle(.secondary).lineLimit(1)
                                Spacer()
                                Text("= " + EWCalc.format(l.result)).monospacedDigit()
                            }
                            .font(.system(size: 12))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Use this result")
                    }
                }
            }
            Text("Tip: 200 + 15% adds 15 %. Use : or / to divide.").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(width: 260)
    }

    private func key(_ k: String) -> some View {
        let isOp = "÷×−+=".contains(k)
        let mapped: String = ["÷": "/", "×": "*", "−": "-"][k] ?? k
        return Button { m.press(mapped, ctx.item.id) } label: {
            Text(k)
                .font(.system(size: 16, weight: isOp ? .semibold : .regular, design: .rounded))
                .frame(maxWidth: .infinity, minHeight: 32)
                .foregroundStyle(k == "=" ? Color.white : (isOp ? ctx.accent : Color.primary))
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(k == "=" ? ctx.accent : Color.primary.opacity(isOp ? 0.1 : 0.06)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(k == "=" ? .defaultAction : nil)
    }
}

// MARK: - 2. Snippets

struct EWSnippet: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var text: String
}

final class EWSnippetsModel: ObservableObject {
    static let shared = EWSnippetsModel()
    /// Snippet being written or edited, per widget.
    @Published var draft: [UUID: EWSnippet] = [:]
    @Published var copied: UUID?
    private var cache: [UUID: [EWSnippet]] = [:]

    static let sample: [EWSnippet] = [
        EWSnippet(title: "Kind regards", text: "Kind regards,\nYour Name"),
        EWSnippet(title: "Meeting link", text: "https://example.com/meet"),
        EWSnippet(title: "Today's date", text: "{date}"),
    ]

    func items(_ ctx: WidgetContext) -> [EWSnippet] {
        if !ctx.interactive { return Self.sample }
        if let c = cache[ctx.item.id] { return c }
        let l = Self.decode(ctx.config["snippets"])
        cache[ctx.item.id] = l
        return l
    }

    func forget(_ id: UUID) { cache[id] = nil; draft[id] = nil }

    func save(_ s: EWSnippet, _ ctx: WidgetContext) {
        let title = s.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var clean = s
        clean.title = title.isEmpty ? String(s.text.split(separator: "\n").first ?? "Snippet").prefix(40).description : title
        var l = items(ctx)
        if let i = l.firstIndex(where: { $0.id == s.id }) { l[i] = clean } else { l.append(clean) }
        store(l, ctx)
        draft[ctx.item.id] = nil
    }

    func delete(_ id: UUID, _ ctx: WidgetContext) {
        store(items(ctx).filter { $0.id != id }, ctx)
        draft[ctx.item.id] = nil
    }

    func move(_ id: UUID, by delta: Int, _ ctx: WidgetContext) {
        var l = items(ctx)
        guard let i = l.firstIndex(where: { $0.id == id }), l.indices.contains(i + delta) else { return }
        l.swapAt(i, i + delta)
        store(l, ctx)
    }

    func copy(_ s: EWSnippet) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.expand(s.text), forType: .string)
        copied = s.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in if self?.copied == s.id { self?.copied = nil } }
    }

    private func store(_ l: [EWSnippet], _ ctx: WidgetContext) {
        objectWillChange.send()
        cache[ctx.item.id] = l
        ctx.setConfig("snippets", l.isEmpty ? nil : Self.encode(l))
    }

    /// {date} and {time} fill in today's date and the current time.
    static func expand(_ text: String, now: Date = Date()) -> String {
        guard text.contains("{") else { return text }
        let date = now.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: appLocale, calendar: ewCalendar))
        let time = now.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: appLocale, calendar: ewCalendar))
        return text.replacingOccurrences(of: "{date}", with: date).replacingOccurrences(of: "{time}", with: time)
    }

    static func decode(_ json: String?) -> [EWSnippet] {
        guard let data = json?.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([EWSnippet].self, from: data)) ?? []
    }

    static func encode(_ l: [EWSnippet]) -> String {
        (try? JSONEncoder().encode(l)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }
}

struct SnippetsWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = EWSnippetsModel.shared
    var body: some View {
        let n = m.items(ctx).count
        CWFace(ctx: ctx, symbol: "text.quote", label: n == 0 ? "Snippets" : (n == 1 ? "1 Snippet" : "\(n) Snippets"))
            .onTapGesture { if ctx.interactive { ctx.openPopover() } }
    }
}

struct SnippetsWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = EWSnippetsModel.shared
    var body: some View {
        let l = m.items(ctx)
        if l.isEmpty { Text("No snippets yet") }
        ForEach(l) { s in Button("Copy “\(s.title)”") { m.copy(s) } }
        Divider()
        Button("New Snippet…") { m.draft[ctx.item.id] = EWSnippet(title: "", text: ""); ctx.openPopover() }
    }
}

struct SnippetsWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = EWSnippetsModel.shared

    var body: some View {
        let id = ctx.item.id
        let items = m.items(ctx)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "text.quote").foregroundStyle(ctx.accent)
                Text("Snippets").font(.headline)
                Spacer()
                if m.draft[id] == nil {
                    Button { m.draft[id] = EWSnippet(title: "", text: "") } label: { Label("New", systemImage: "plus") }
                        .buttonStyle(.link).font(.system(size: 12))
                }
            }
            if let d = m.draft[id] {
                editor(d)
            } else if items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "text.quote").font(.system(size: 26)).foregroundStyle(ctx.accent)
                    Text("No snippets yet").foregroundStyle(.secondary)
                    Text("Save text you type often – a sign-off, an address, a link – and copy it with one click.")
                        .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 100)
            } else {
                let list = VStack(spacing: 4) { ForEach(items) { row($0, items: items) } }
                if items.count > 7 { ScrollView { list }.frame(height: 320) } else { list }
                Text("Click to copy, then paste with ⌘V").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    private func row(_ s: EWSnippet, items: [EWSnippet]) -> some View {
        let copied = m.copied == s.id
        return HStack(spacing: 8) {
            Button {
                m.copy(s)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { ctx.closePopover() }
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Text(EWSnippetsModel.expand(s.text).replacingOccurrences(of: "\n", with: " "))
                            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if copied {
                        Label("Copied", systemImage: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(ctx.accent)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                Button("Edit") { m.draft[ctx.item.id] = s }
                if items.first?.id != s.id { Button("Move Up") { m.move(s.id, by: -1, ctx) } }
                if items.last?.id != s.id { Button("Move Down") { m.move(s.id, by: 1, ctx) } }
                Divider()
                Button("Delete") { m.delete(s.id, ctx) }
            } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(copied ? 0.1 : 0.05)))
    }

    private func editor(_ d: EWSnippet) -> some View {
        let id = ctx.item.id
        let isNew = !m.items(ctx).contains { $0.id == d.id }
        return VStack(alignment: .leading, spacing: 8) {
            TextField("Name (optional)", text: Binding(get: { m.draft[id]?.title ?? "" }, set: { m.draft[id]?.title = $0 }))
                .textFieldStyle(.roundedBorder)
            TextEditor(text: Binding(get: { m.draft[id]?.text ?? "" }, set: { m.draft[id]?.text = $0 }))
                .font(.system(size: 13))
                .frame(height: 96)
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
            Text("{date} and {time} fill in today's date and the time when you copy.")
                .font(.caption).foregroundStyle(.tertiary)
            HStack {
                if !isNew {
                    Button("Delete", role: .destructive) { m.delete(d.id, ctx) }
                }
                Spacer()
                Button("Cancel") { m.draft[id] = nil }
                Button("Save") { if let cur = m.draft[id] { m.save(cur, ctx) } }
                    .keyboardShortcut(.defaultAction)
                    .disabled((m.draft[id]?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}

// MARK: - 3. QR Code

enum EWQR {
    /// Comfortably under the QR limit at the "M" error-correction level (2,331 bytes).
    static let maxBytes = 2000

    static func image(_ text: String, scale: CGFloat = 8) -> NSImage? {
        let data = Data(text.utf8)
        guard !data.isEmpty, data.count <= maxBytes, let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(data, forKey: "inputMessage")
        f.setValue("M", forKey: "inputCorrectionLevel")
        guard let code = f.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) else { return nil }
        // A white border (the "quiet zone") so scanners find the code on any background.
        let frame = code.extent.insetBy(dx: -3 * scale, dy: -3 * scale)
        let out = code.composited(over: CIImage(color: .white).cropped(to: frame))
        guard let cg = CIContext().createCGImage(out, from: frame) else { return nil }
        return NSImage(cgImage: cg, size: frame.size)
    }
}

final class EWQRModel: ObservableObject {
    static let shared = EWQRModel()
    @Published var text: [UUID: String] = [:]
    @Published var copied: UUID?

    static func clipboardText() -> String? {
        guard let s = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !s.isEmpty, s.utf8.count <= EWQR.maxBytes else { return nil }
        return s
    }

    func copyImage(_ img: NSImage, _ id: UUID) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([img])
        copied = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in if self?.copied == id { self?.copied = nil } }
    }

    func save(_ img: NSImage) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "QR Code.png"
        guard panel.runModal() == .OK, let url = panel.url,
              let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
    }
}

struct QRCodeWidget: View {
    let ctx: WidgetContext
    var body: some View {
        CWFace(ctx: ctx, symbol: "qrcode", label: "QR Code")
            .onTapGesture { if ctx.interactive { ctx.openPopover() } }
    }
}

struct QRCodeWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = EWQRModel.shared

    var body: some View {
        let id = ctx.item.id
        let text = m.text[id] ?? ""
        let img = EWQR.image(text)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "qrcode").foregroundStyle(ctx.accent)
                Text("QR Code").font(.headline)
                Spacer()
                Button("Use Clipboard") { if let s = EWQRModel.clipboardText() { m.text[id] = s } }
                    .buttonStyle(.link).font(.system(size: 12))
                    .disabled(EWQRModel.clipboardText() == nil)
            }
            TextField("A link or any text", text: Binding(get: { m.text[id] ?? "" }, set: { m.text[id] = $0 }), axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...4)
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white)
                if let img {
                    Image(nsImage: img).interpolation(.none).resizable().scaledToFit().padding(6)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "qrcode").font(.system(size: 40)).foregroundStyle(.black.opacity(0.15))
                        Text(text.utf8.count > EWQR.maxBytes ? "Too long for a QR code" : "Type or paste something")
                            .font(.system(size: 12)).foregroundStyle(.black.opacity(0.45))
                    }
                }
            }
            .frame(width: 220, height: 220)
            .frame(maxWidth: .infinity)
            HStack {
                Text("Scan it with your phone's camera").font(.caption).foregroundStyle(.tertiary)
                Spacer()
                if let img {
                    Button { m.copyImage(img, id) } label: { Image(systemName: m.copied == id ? "checkmark" : "doc.on.doc") }
                        .help("Copy image")
                    Button { m.save(img) } label: { Image(systemName: "square.and.arrow.down") }
                        .help("Save as PNG…")
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 280)
        .onAppear {
            if (m.text[id] ?? "").isEmpty, let s = EWQRModel.clipboardText() { m.text[id] = s }
        }
    }
}

// MARK: - 4. Internet Speed

final class EWSpeedModel: ObservableObject {
    static let shared = EWSpeedModel()

    struct Result: Codable, Equatable {
        var down: Double          // Mbit/s
        var up: Double            // Mbit/s
        var latency: Double?      // ms (idle round trip)
        var rpm: Double?          // responsiveness, round trips per minute under load
        var date: Date
    }

    @Published private(set) var running = false
    @Published private(set) var last: Result?
    @Published private(set) var online = true
    @Published private(set) var failed = false
    private var monitor: NWPathMonitor?
    private var process: Process?
    private static let key = "speedTest.last"

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key) { last = try? JSONDecoder().decode(Result.self, from: data) }
        let mon = NWPathMonitor()
        mon.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async { self?.online = path.status == .satisfied }
        }
        mon.start(queue: DispatchQueue.global(qos: .utility))
        monitor = mon
    }

    /// Reads `networkQuality -c` JSON (throughput in bits per second).
    static func parse(_ data: Data, date: Date = Date()) -> Result? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func num(_ k: String) -> Double? { (obj[k] as? NSNumber)?.doubleValue }
        guard let dl = num("dl_throughput"), let ul = num("ul_throughput") else { return nil }
        return Result(down: dl / 1_000_000, up: ul / 1_000_000, latency: num("base_rtt"),
                      rpm: num("responsiveness") ?? num("dl_responsiveness"), date: date)
    }

    static func mbps(_ v: Double) -> String {
        v < 10 ? String(format: "%.1f", v) : String(Int(v.rounded()))
    }

    static func quality(_ rpm: Double?) -> String? {
        guard let rpm else { return nil }
        return rpm >= 1000 ? "High" : (rpm >= 300 ? "Medium" : "Low")
    }

    func run() {
        guard !running else { return }
        running = true
        failed = false
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
            p.arguments = ["-c"]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            DispatchQueue.main.async { self?.process = p }
            var result: Result?
            do {
                try p.run()
                // networkQuality normally ends by itself after about 20 s; never let it run on for more than 90 s.
                let watchdog = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 90, execute: watchdog)
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                watchdog.cancel()
                if p.terminationStatus == 0 { result = Self.parse(data) }
            } catch {}
            DispatchQueue.main.async {
                guard let self else { return }
                let stopped = self.process?.terminationReason == .uncaughtSignal
                self.process = nil
                self.running = false
                if let result {
                    self.last = result
                    if let data = try? JSONEncoder().encode(result) { UserDefaults.standard.set(data, forKey: Self.key) }
                } else if !stopped {
                    self.failed = true
                }
            }
        }
    }

    func stop() { process?.terminate() }
}

struct SpeedTestWidget: View {
    let ctx: WidgetContext
    @ObservedObject var m = EWSpeedModel.shared
    static let widthFactor: CGFloat = 1.5

    var body: some View {
        let s = ctx.size
        let sample = EWSpeedModel.Result(down: 312, up: 48, latency: 18, rpm: 1400, date: Date())
        let last = ctx.interactive ? m.last : sample
        let online = ctx.interactive ? m.online : true
        let running = ctx.interactive && m.running
        Group {
            if running {
                VStack(spacing: s * 0.08) {
                    ProgressView().controlSize(.small).scaleEffect(max(0.6, s / 60))
                    Text("Testing…").font(.system(size: s * 0.16, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                }
            } else if !online {
                VStack(spacing: s * 0.05) {
                    Image(systemName: "wifi.slash").font(.system(size: s * 0.28, weight: .medium)).foregroundStyle(.red)
                    Text("Offline").font(.system(size: s * 0.16, weight: .semibold, design: .rounded)).foregroundStyle(.red)
                }
            } else if let last {
                HStack(spacing: s * 0.06) {
                    VStack(alignment: .leading, spacing: s * 0.02) {
                        line("arrow.down", EWSpeedModel.mbps(last.down), color: ctx.accent)
                        line("arrow.up", EWSpeedModel.mbps(last.up), color: .secondary)
                    }
                    Text("Mbps").font(.system(size: s * 0.12, weight: .semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(-90)).fixedSize().frame(width: s * 0.14)
                }
            } else {
                VStack(spacing: s * 0.05) {
                    Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: s * 0.28, weight: .medium)).foregroundStyle(ctx.accent)
                    Text(m.failed ? "Test failed" : "Test Speed").font(.system(size: s * 0.16, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .tile(width: s * Self.widthFactor, height: s, enabled: ctx.tiles)
        .overlay(alignment: .topTrailing) {
            Circle().fill(online ? Color.green : Color.red)
                .frame(width: max(4, s * 0.09), height: max(4, s * 0.09))
                .padding(s * 0.1)
        }
        .onTapGesture { if ctx.interactive && !m.running && m.online { m.run() } }
        .help(help(last))
    }

    private func line(_ symbol: String, _ value: String, color: Color) -> some View {
        let s = ctx.size
        return HStack(spacing: s * 0.04) {
            Image(systemName: symbol).font(.system(size: s * 0.14, weight: .bold)).foregroundStyle(color)
            Text(value).font(.system(size: s * 0.24, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5)
        }
    }

    private func help(_ r: EWSpeedModel.Result?) -> String {
        if m.running { return "Testing your internet speed…" }
        if !m.online { return "No internet connection" }
        guard let r else { return "Click to test your internet speed (takes about 20 seconds)" }
        var parts = ["Download \(EWSpeedModel.mbps(r.down)) Mbps", "upload \(EWSpeedModel.mbps(r.up)) Mbps"]
        if let l = r.latency { parts.append("latency \(Int(l.rounded())) ms") }
        let when = r.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: appLocale, calendar: ewCalendar))
        return parts.joined(separator: ", ") + " (\(when)). Click to test again."
    }
}

struct SpeedTestWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = EWSpeedModel.shared
    var body: some View {
        if m.running {
            Button("Stop Test") { m.stop() }
        } else {
            Button("Test Internet Speed") { m.run() }.disabled(!m.online)
        }
        if let r = m.last {
            let when = r.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: appLocale, calendar: ewCalendar))
            Text("Last test: \(when)")
            if let l = r.latency { Text("Latency: \(Int(l.rounded())) ms") }
            if let q = EWSpeedModel.quality(r.rpm) { Text("Responsiveness: \(q)") }
        }
        Button("Network Settings…") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") { NSWorkspace.shared.open(url) }
        }
    }
}

// MARK: - Meeting links (for the Next Meeting widget)

enum MeetingLink {
    /// Hosts of the video-call services we offer a Join button for, with a display name.
    private static let services: [(suffix: String, name: String)] = [
        ("teams.microsoft.com", "Teams"), ("teams.live.com", "Teams"),
        ("zoom.us", "Zoom"), ("meet.google.com", "Google Meet"), ("webex.com", "Webex"),
        ("facetime.apple.com", "FaceTime"), ("whereby.com", "Whereby"), ("meet.jit.si", "Jitsi"),
    ]

    static func service(_ url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        // Teams help links ("…/meetingOptions", "aka.ms/JoinTeamsMeeting") aren't joins.
        if url.path.lowercased().contains("meetingoptions") { return nil }
        return services.first { host == $0.suffix || host.hasSuffix("." + $0.suffix) }?.name
    }

    /// Outlook "Safe Links" wrap the real address: …safelinks.protection.outlook.com/?url=<encoded>.
    static func unwrap(_ url: URL) -> URL {
        guard let host = url.host?.lowercased(), host.hasSuffix("safelinks.protection.outlook.com"),
              let inner = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
              let real = URL(string: inner) else { return url }
        return real
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// The first video-call link in the given texts (event URL, location, notes).
    static func find(in texts: [String]) -> URL? {
        for text in texts where !text.isEmpty {
            let range = NSRange(text.startIndex..., in: text)
            for match in detector?.matches(in: text, range: range) ?? [] {
                guard let raw = match.url else { continue }
                let url = unwrap(raw)
                if url.scheme?.hasPrefix("http") == true, service(url) != nil { return url }
            }
        }
        return nil
    }

    static func url(for e: EKEvent) -> URL? {
        find(in: [e.url?.absoluteString, e.location, e.notes].compactMap { $0 })
    }

    /// Teams links open straight in the Teams app when it's installed (instead of a browser page first).
    static func open(_ url: URL) {
        var target = url
        if service(url) == "Teams", let app = URL(string: "msteams:"), NSWorkspace.shared.urlForApplication(toOpen: app) != nil,
           var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            c.scheme = "msteams"
            if let u = c.url { target = u }
        }
        NSWorkspace.shared.open(target)
    }
}
