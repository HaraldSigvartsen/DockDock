import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Theme library (naming, files, validation)

/// Why a theme file couldn't be imported; the text is what the person sees.
enum ThemeImportError: Error, Equatable, LocalizedError {
    case tooLarge, notJSON, notATheme, unreadable
    var errorDescription: String? {
        switch self {
        case .tooLarge: return "The file is too large to be a theme."
        case .notJSON: return "The file isn't a theme file (it isn't valid JSON)."
        case .notATheme: return "The file doesn't look like a DockDock theme."
        case .unreadable: return "The file couldn't be read."
        }
    }
}

/// Everything about themes that needs no window: unique names, copies, the file format and the safe way in.
/// A theme file is plain JSON: `{"dockdockTheme": 1, "theme": { … }}`. Import also takes a bare theme object.
enum ThemeLibrary {
    static let fileExtension = "dockdocktheme"
    static let formatKey = "dockdockTheme"
    static let maxFileSize = 512 * 1024
    static let maxNameLength = 48

    /// One home for the ranges, so the editor's sliders and the importer's clamping agree.
    static let borderWidth = 0.0...4.0
    static let cornerRadius = 0.0...0.5
    static let saturation = 0.0...2.0
    static let brightness = -0.5...0.5
    static let iconOpacity = 0.3...1.0

    static var fileType: UTType { UTType(filenameExtension: fileExtension, conformingTo: .json) ?? .json }

    // MARK: Names

    /// "Midnight 2" → "Midnight": the name without a trailing counter.
    static func stem(_ name: String) -> String {
        let parts = name.split(separator: " ", omittingEmptySubsequences: true)
        if parts.count > 1, let last = parts.last, last.count <= 2, Int(last) != nil {
            return parts.dropLast().joined(separator: " ")
        }
        return name
    }

    private static func contains(_ names: [String], _ n: String) -> Bool {
        names.contains { $0.caseInsensitiveCompare(n) == .orderedSame }
    }

    /// `name` itself when it's free, else "Name 2", "Name 3" …
    static func uniqueName(_ name: String, existing: [String]) -> String {
        if !contains(existing, name) { return name }
        return nextCounted(stem(name), existing: existing)
    }

    /// The name of a copy: always a new one, "Name" → "Name 2", "Name 2" → "Name 3".
    static func copyName(of name: String, existing: [String]) -> String {
        nextCounted(stem(name), existing: existing)
    }

    private static func nextCounted(_ stem: String, existing: [String]) -> String {
        var n = 2
        while contains(existing, "\(stem) \(n)") { n += 1 }
        return "\(stem) \(n)"
    }

    /// A name that's safe to show and store: one line, trimmed, not too long, never empty.
    static func cleanName(_ name: String, fallback: String = "Custom Theme") -> String {
        let oneLine = name.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let cut = String(oneLine.prefix(maxNameLength)).trimmingCharacters(in: .whitespaces)
        return cut.isEmpty ? fallback : cut
    }

    // MARK: Copies and limits

    /// A copy that's a custom theme of its own: new id, never a preset.
    static func copy(of t: Theme, existingNames: [String]) -> Theme {
        var c = t
        c.id = UUID().uuidString
        c.name = copyName(of: t.name, existing: existingNames)
        return c
    }

    /// The theme with every number inside the range the editor offers, so a hand-edited or foreign file can't
    /// produce a bar that's invisible or absurd.
    static func clamped(_ t: Theme) -> Theme {
        func c(_ v: RGBA) -> RGBA {
            func u(_ x: Double) -> Double { x.isFinite ? min(1, max(0, x)) : 0 }
            return RGBA(u(v.r), u(v.g), u(v.b), u(v.a))
        }
        func r(_ x: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
            x.isFinite ? min(range.upperBound, max(range.lowerBound, x)) : fallback
        }
        var n = t
        n.color1 = c(t.color1); n.color2 = c(t.color2); n.borderColor = c(t.borderColor)
        n.iconTint = c(t.iconTint); n.indicatorColor = c(t.indicatorColor); n.accent = c(t.accent)
        n.accent.a = 1
        n.borderWidth = r(t.borderWidth, borderWidth, 0.5)
        n.cornerRadius = r(t.cornerRadius, cornerRadius, 0.32)
        n.iconSaturation = r(t.iconSaturation, saturation, 1)
        n.iconBrightness = r(t.iconBrightness, brightness, 0)
        n.iconOpacity = r(t.iconOpacity, iconOpacity, 1)
        return n
    }

    // MARK: Files

    static func export(_ t: Theme) -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let body = try? enc.encode(t),
              let obj = try? JSONSerialization.jsonObject(with: body) else { return Data() }
        let wrapped: [String: Any] = [formatKey: 1, "theme": obj]
        return (try? JSONSerialization.data(withJSONObject: wrapped, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }

    /// The keys a theme has, found by encoding a default one so the list can't fall behind the model.
    private static let knownKeys: Set<String> = {
        guard let d = try? JSONEncoder().encode(Theme()),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [] }
        return Set(o.keys).subtracting(["id", "name"])
    }()

    /// Reads a theme from file contents, defensively: size limit, JSON object only, the app's tolerant decoder
    /// (missing and unknown fields are fine), numbers clamped, a fresh id so an import never overwrites anything,
    /// and a name that doesn't collide with an existing one.
    static func importTheme(from data: Data, existingNames: [String]) -> Result<Theme, ThemeImportError> {
        if data.count > maxFileSize { return .failure(.tooLarge) }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .failure(.notJSON) }
        var body = root
        if root[formatKey] != nil || root["theme"] is [String: Any], let inner = root["theme"] as? [String: Any] { body = inner }
        guard !knownKeys.isDisjoint(with: body.keys),
              let bodyData = try? JSONSerialization.data(withJSONObject: body),
              var t = try? JSONDecoder().decode(Theme.self, from: bodyData) else { return .failure(.notATheme) }
        t = clamped(t)
        t.id = UUID().uuidString
        t.name = uniqueName(cleanName(body["name"] as? String ?? "", fallback: "Imported Theme"), existing: existingNames)
        return .success(t)
    }

    static func importTheme(at url: URL, existingNames: [String]) -> Result<Theme, ThemeImportError> {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        if size > maxFileSize { return .failure(.tooLarge) }
        guard let data = try? Data(contentsOf: url) else { return .failure(.unreadable) }
        return importTheme(from: data, existingNames: existingNames)
    }
}

// MARK: - Store actions

extension Store {
    var allThemes: [Theme] { Theme.presets + config.settings.customThemes }
    var themeNames: [String] { allThemes.map(\.name) }
    func customTheme(_ id: String) -> Theme? { config.settings.customThemes.first { $0.id == id } }

    /// Adds or updates a custom theme and every dock showing it (docks keep their own copy of a theme). A preset is
    /// never overwritten: it's saved as a new custom theme. `dock` also switches that dock to the theme.
    @discardableResult
    func saveTheme(_ theme: Theme, applyTo dock: UUID? = nil) -> Theme {
        var t = ThemeLibrary.clamped(theme)
        if t.isPreset { t.id = UUID().uuidString }
        var c = config
        let taken = Theme.presets.map(\.name) + c.settings.customThemes.filter { $0.id != t.id }.map(\.name)
        t.name = ThemeLibrary.uniqueName(ThemeLibrary.cleanName(t.name), existing: taken)
        if let i = c.settings.customThemes.firstIndex(where: { $0.id == t.id }) {
            c.settings.customThemes[i] = t
        } else {
            c.settings.customThemes.append(t)
        }
        for i in c.docks.indices where c.docks[i].theme.id == t.id || c.docks[i].id == dock { c.docks[i].theme = t }
        config = c
        return t
    }

    /// A copy of any theme (a preset too) as a new custom theme, named "Name 2".
    @discardableResult
    func duplicateTheme(_ t: Theme, applyTo dock: UUID? = nil) -> Theme {
        saveTheme(ThemeLibrary.copy(of: t, existingNames: themeNames), applyTo: dock)
    }

    /// Custom themes only. Docks that showed it go back to the first preset.
    func deleteTheme(_ id: String) {
        guard !id.hasPrefix("preset."), customTheme(id) != nil else { return }
        var c = config
        c.settings.customThemes.removeAll { $0.id == id }
        for i in c.docks.indices where c.docks[i].theme.id == id { c.docks[i].theme = Theme.presets[0] }
        config = c
    }

    func renameTheme(_ id: String, to name: String) {
        guard var t = customTheme(id) else { return }
        t.name = name
        saveTheme(t)
    }

    func importTheme(at url: URL, applyTo dock: UUID?) -> Result<Theme, ThemeImportError> {
        switch ThemeLibrary.importTheme(at: url, existingNames: themeNames) {
        case .success(let t): return .success(saveTheme(t, applyTo: dock))
        case .failure(let e): return .failure(e)
        }
    }
}

// MARK: - Panels

/// Open and save panels for theme files (used by the Theme page and the editor).
enum ThemeFiles {
    @MainActor static func chooseImports() -> [URL] {
        NSApp.activate(ignoringOtherApps: true)
        let p = NSOpenPanel()
        p.title = "Import Theme"
        p.message = "Choose one or more DockDock theme files."
        p.allowedContentTypes = [ThemeLibrary.fileType, .json]
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        return p.runModal() == .OK ? p.urls : []
    }

    @MainActor static func chooseExportURL(for t: Theme) -> URL? {
        NSApp.activate(ignoringOtherApps: true)
        let p = NSSavePanel()
        p.title = "Export Theme"
        p.allowedContentTypes = [ThemeLibrary.fileType]
        let safe = t.name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
        p.nameFieldStringValue = safe + "." + ThemeLibrary.fileExtension
        return p.runModal() == .OK ? p.url : nil
    }

    @MainActor static func export(_ t: Theme) -> String? {
        guard let url = chooseExportURL(for: t) else { return nil }
        do {
            try ThemeLibrary.export(t).write(to: url, options: .atomic)
            return "Exported “\(t.name)”"
        } catch {
            warn("Couldn't export the theme", error.localizedDescription)
            return nil
        }
    }

    @MainActor static func warn(_ title: String, _ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = title
        a.informativeText = message
        a.runModal()
    }

    /// Asks before deleting; true when the person confirmed.
    @MainActor static func confirmDelete(_ t: Theme, docksUsing: Int) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = "Delete “\(t.name)”?"
        a.informativeText = docksUsing > 0
            ? "\(docksUsing == 1 ? "A Dock uses" : "\(docksUsing) Docks use") this theme and will switch to Liquid Glass. This can't be undone."
            : "This can't be undone."
        a.addButton(withTitle: "Delete")
        a.addButton(withTitle: "Cancel")
        return a.runModal() == .alertFirstButtonReturn
    }
}

// MARK: - Editor

/// What the editor opens with. `start` is what "Reset" returns to.
struct ThemeEditSession: Identifiable {
    let id = UUID()
    let start: Theme
    /// Not in the library yet: Save adds it (and switches the dock to it).
    let isNew: Bool

    /// New Theme: a copy of `base` with its own id and name.
    static func new(from base: Theme, store: Store) -> ThemeEditSession {
        ThemeEditSession(start: ThemeLibrary.copy(of: base, existingNames: store.themeNames), isNew: true)
    }

    /// Edit Theme: a custom theme, or an older edited copy that was never saved to the library.
    static func edit(_ t: Theme, store: Store) -> ThemeEditSession {
        ThemeEditSession(start: t, isNew: store.customTheme(t.id) == nil)
    }
}

/// Sample desktops behind the live preview.
enum PreviewWallpaper: String, CaseIterable, Identifiable {
    case light, dark, colorful
    var id: String { rawValue }
    var title: String { self == .colorful ? "Colourful" : rawValue.capitalized }

    @ViewBuilder var view: some View {
        switch self {
        case .light:
            LinearGradient(colors: [Color(red: 0.93, green: 0.95, blue: 0.99), Color(red: 0.80, green: 0.86, blue: 0.96),
                                    Color(red: 0.96, green: 0.88, blue: 0.90)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .dark:
            LinearGradient(colors: [Color(red: 0.05, green: 0.06, blue: 0.12), Color(red: 0.12, green: 0.10, blue: 0.24),
                                    Color(red: 0.03, green: 0.14, blue: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .colorful:
            Wallpaper()
        }
    }
    /// The menu bar over this wallpaper: dark text on light pictures.
    var barText: Color { self == .light ? .black.opacity(0.75) : .white.opacity(0.9) }
}

/// The text being typed in a hex field (state lives in an object, not in @State).
final class HexFieldText: ObservableObject {
    @Published var text = ""
}

/// What the editor is editing right now.
final class ThemeEditorModel: ObservableObject {
    @Published var draft: Theme
    @Published var wallpaper: PreviewWallpaper
    init(_ start: Theme, wallpaper: PreviewWallpaper) { draft = start; self.wallpaper = wallpaper }
}

/// A hex field and a colour well for one colour. Typing commits on Return or when the field loses focus;
/// anything that isn't a colour snaps back.
struct ColorField: View {
    @Binding var value: RGBA
    var alpha = true
    @StateObject private var field = HexFieldText()
    @FocusState private var focused: Bool
    private var text: Binding<String> { Binding(get: { field.text }, set: { field.text = $0 }) }

    private var shown: String {
        if alpha && value.a < 0.995 {
            return value.hexString + String(format: "%02X", Int((value.a * 255).rounded()))
        }
        return value.hexString
    }

    var body: some View {
        HStack(spacing: 8) {
            TextField("#RRGGBB", text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .frame(width: 96)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, now in if !now { commit() } }
                .onChange(of: value) { _, _ in if !focused { field.text = shown } }
                .onAppear { field.text = shown }
            ColorPicker("Colour", selection: Binding(get: { value.color }, set: { value = RGBA($0).with(alpha: alpha ? RGBA($0).a : 1) }),
                        supportsOpacity: alpha)
                .labelsHidden()
        }
    }

    private func commit() {
        let digits = field.text.trimmingCharacters(in: CharacterSet(charactersIn: "# \n"))
        if var c = RGBA(hexString: field.text) {
            // Six digits keep the current opacity; eight set it.
            if digits.count != 8 { c.a = value.a }
            if !alpha { c.a = 1 }
            if c != value { value = c }
        }
        field.text = shown
    }
}

/// The theme editor: a live preview on a few desktops on the left, every control of the theme on the right.
/// Changes stay in the editor until Save, so Cancel throws them away.
struct ThemeEditorView: View {
    let session: ThemeEditSession
    var dockID: UUID?
    /// Called with the saved theme, or nil when closed without saving.
    var onClose: (Theme?) -> Void
    /// Draws all controls at full height instead of in a scroll view (for pictures of the whole editor).
    var tall = false

    @ObservedObject var store = Store.shared
    @StateObject private var model: ThemeEditorModel
    private var draft: Theme { model.draft }
    private var wallpaper: PreviewWallpaper { model.wallpaper }

    init(session: ThemeEditSession, dockID: UUID?, wallpaper: PreviewWallpaper = .colorful, tall: Bool = false,
         onClose: @escaping (Theme?) -> Void) {
        self.tall = tall
        self.session = session
        self.dockID = dockID
        self.onClose = onClose
        _model = StateObject(wrappedValue: ThemeEditorModel(session.start, wallpaper: wallpaper))
    }

    private var inLibrary: Bool { store.customTheme(draft.id) != nil }
    private var changed: Bool { draft != session.start }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                left.frame(width: 340).padding(20)
                Divider()
                if tall { controls.padding(20) } else { ScrollView { controls.padding(20) } }
            }
            Divider()
            footer.padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(width: 860, height: tall ? nil : 620)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(draft.accent.color)
        .appLocaleEnvironment()
    }

    // MARK: Left: name and live preview

    private var left: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(text: session.isNew && !inLibrary ? "New Theme" : "Theme")
                TextField("Theme name", text: $model.draft.name)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 15, weight: .semibold))
            }
            preview
            Picker("Preview desktop", selection: $model.wallpaper) {
                ForEach(PreviewWallpaper.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            Text("The preview shows your Dock's own icons over a sample desktop.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if inLibrary {
                HStack {
                    Button { duplicate() } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                        .help("Adds a copy with your current changes and closes the editor")
                    Button(role: .destructive) { delete() } label: { Label("Delete…", systemImage: "trash") }
                    Spacer()
                }
            }
        }
    }

    private var preview: some View {
        ZStack(alignment: .bottom) {
            wallpaper.view
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("Selected")
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(draft.accent.color))
                    Spacer()
                    Image(systemName: "dock.rectangle").font(.system(size: 11))
                        .foregroundStyle(wallpaper.barText)
                        .overlay(alignment: .topTrailing) {
                            Circle().fill(draft.accent.color).frame(width: 7, height: 7)
                                .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1))
                                .offset(x: 4, y: -3)
                        }
                        .padding(.trailing, 4)
                }
                .padding(.horizontal, 8).frame(height: 20)
                .background(wallpaper == .light ? Color.white.opacity(0.4) : Color.black.opacity(0.28))
                Spacer()
            }
            DockPreview(theme: draft, dockID: dockID, height: 56, count: 5)
                .padding(.bottom, 20)
        }
        .frame(height: 240)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
    }

    // MARK: Right: controls

    private var controls: some View {
        let kind = draft.background
        return VStack(alignment: .leading, spacing: 20) {
            Card(title: "Background") {
                Row(title: "Type", last: kind == .transparent) {
                    Picker("Background type", selection: $model.draft.background) {
                        ForEach(BackgroundKind.allCases) { Text($0.title).tag($0) }
                    }.labelsHidden().frame(width: 180)
                }
                if kind != .transparent {
                    Row(title: kind == .gradient ? "Colour 1" : (kind == .solid ? "Colour" : "Tint"), last: kind == .solid) {
                        ColorField(value: $model.draft.color1)
                    }
                }
                if kind == .gradient {
                    Row(title: "Colour 2", last: true) { ColorField(value: $model.draft.color2) }
                }
                if kind == .liquidGlass || kind == .glass {
                    SliderRow(title: "Tint strength", value: $model.draft.color1.a, range: 0...1, step: 0.01,
                              format: { "\(Int(($0 * 100).rounded())) %" }, last: true,
                              subtitle: "0 % is clear glass")
                }
            }

            Card(title: "Text and Symbols") {
                Row(title: "Scheme", subtitle: "Auto follows the system. Light and Dark force the bar's look", last: true) {
                    Picker("Text scheme", selection: $model.draft.text) {
                        ForEach(TextScheme.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 200)
                }
            }

            Card(title: "Border") {
                Row(title: "Outline", subtitle: "A thin line around the Dock", last: !draft.showBorder) {
                    Toggle("Outline", isOn: $model.draft.showBorder).labelsHidden().toggleStyle(.switch)
                }
                if draft.showBorder {
                    Row(title: "Colour") { ColorField(value: $model.draft.borderColor) }
                    SliderRow(title: "Width", value: $model.draft.borderWidth, range: ThemeLibrary.borderWidth, step: 0.5,
                              format: { String(format: "%.1f pt", $0) }, last: true)
                }
            }

            Card(title: "Shape") {
                SliderRow(title: "Corner radius", value: $model.draft.cornerRadius, range: ThemeLibrary.cornerRadius, step: 0.02,
                          format: { "\(Int($0 * 200)) %" }, last: true, subtitle: "0 % square, 100 % pill")
            }

            Card(title: "Shadow") {
                Row(title: "Under the bar", subtitle: "A soft shadow beneath the Dock") {
                    Toggle("Shadow under the bar", isOn: $model.draft.shadow).labelsHidden().toggleStyle(.switch)
                }
                Row(title: "Under icons", subtitle: draft.iconShadowStyle == .glow ? "Glows in the accent colour" : nil, last: true) {
                    Picker("Shadow under icons", selection: $model.draft.iconShadowStyle) {
                        ForEach(IconShadowStyle.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 250)
                }
            }

            Card(title: "Icons") {
                Row(title: "Style") {
                    Picker("Icon style", selection: $model.draft.iconMode) {
                        ForEach(IconMode.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 250)
                }
                if draft.iconMode == .tinted {
                    Row(title: "Tint") { ColorField(value: $model.draft.iconTint, alpha: false) }
                }
                SliderRow(title: "Saturation", value: $model.draft.iconSaturation, range: ThemeLibrary.saturation, step: 0.05,
                          format: { saturationText($0) }, subtitle: "100 % is unchanged")
                SliderRow(title: "Brightness", value: $model.draft.iconBrightness, range: ThemeLibrary.brightness, step: 0.02,
                          format: { brightnessText($0) })
                SliderRow(title: "Opacity", value: $model.draft.iconOpacity, range: ThemeLibrary.iconOpacity, step: 0.05,
                          format: { "\(Int($0 * 100)) %" })
                Row(title: "Shape", subtitle: "Give every icon the same outline") {
                    Picker("Icon shape", selection: $model.draft.iconShape) {
                        ForEach(IconShape.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 230)
                }
                Row(title: "Reflection", subtitle: "A faint mirror image on the bar, towards the screen edge", last: true) {
                    Toggle("Reflection", isOn: $model.draft.iconReflection).labelsHidden().toggleStyle(.switch)
                }
            }

            Card(title: "Running Indicator") {
                Row(title: "Automatic colour", subtitle: "Follows the light or dark text colour", last: draft.autoIndicator) {
                    Toggle("Automatic colour", isOn: $model.draft.autoIndicator).labelsHidden().toggleStyle(.switch)
                }
                if !draft.autoIndicator {
                    Row(title: "Colour", last: true) { ColorField(value: $model.draft.indicatorColor) }
                }
            }
            Text("Dot, line or none is chosen per Dock on the Theme page.")
                .font(.caption).foregroundStyle(.secondary).padding(.top, -12).padding(.leading, 4)

            Card(title: "Accent") {
                Row(title: "Accent colour",
                    subtitle: "Colours selections and highlights, and the update dot in the menu bar") {
                    ColorField(value: $model.draft.accent, alpha: false)
                }
                Row(title: "Background behind widgets", last: true) {
                    Toggle("Background behind widgets", isOn: $model.draft.tileBackgrounds).labelsHidden().toggleStyle(.switch)
                }
            }
        }
    }

    // MARK: Footer and actions

    private var footer: some View {
        HStack {
            Button("Reset to Starting Point") { withAnimation(.easeOut(duration: 0.15)) { model.draft = session.start } }
                .disabled(!changed)
            Spacer()
            Button("Cancel") { onClose(nil) }.keyboardShortcut(.cancelAction)
            Button(session.isNew && !inLibrary ? "Create Theme" : "Save") { save() }
                .keyboardShortcut(.defaultAction)
                .disabled(!changed && !(session.isNew && !inLibrary))
        }
    }

    private func save() {
        onClose(store.saveTheme(draft, applyTo: session.isNew && !inLibrary ? dockID : nil))
    }

    private func duplicate() {
        onClose(store.duplicateTheme(draft, applyTo: dockID))
    }

    private func delete() {
        let using = store.config.docks.filter { $0.theme.id == draft.id }.count
        guard ThemeFiles.confirmDelete(draft, docksUsing: using) else { return }
        store.deleteTheme(draft.id)
        onClose(nil)
    }
}

// MARK: - Snapshot

extension ThemeEditorView {
    /// `--snapshot-settings out.png themeeditor [dock] [light|dark|colorful] [--dark]`: the whole editor drawn in a
    /// real (off-screen) window, so pickers and colour wells show as they do on screen. Backdrop blur isn't drawn.
    @MainActor static func writeSnapshot(to path: String, wallpaper: PreviewWallpaper) {
        let store = Store.shared
        let dock = SettingsNav.shared.dock
        let view = ThemeEditorView(session: .new(from: store.dock(dock).theme, store: store), dockID: dock,
                                   wallpaper: wallpaper, tall: true, onClose: { _ in })
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}
