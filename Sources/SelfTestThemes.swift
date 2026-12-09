import AppKit

/// Self-test checks for the theme editor's library: files, naming and protection of presets. Called from
/// `SelfTest.run`; add checks here, not in SelfTest.swift, so that features built side by side don't collide.
/// `check(ok, message)` prints ok/FAIL like every other check.
enum SelfTestThemes {
    static func run(_ check: (Bool, String) -> Void) {
        let store = Store.shared
        let saved = store.config
        defer { store.config = saved }

        // Naming
        let taken = ["Midnight", "Midnight 2", "Sunset"]
        check(ThemeLibrary.copyName(of: "Sunset", existing: taken) == "Sunset 2"
              && ThemeLibrary.copyName(of: "Midnight", existing: taken) == "Midnight 3"
              && ThemeLibrary.copyName(of: "Midnight 2", existing: taken) == "Midnight 3"
              && ThemeLibrary.copyName(of: "sunset", existing: taken) == "sunset 2",
              "a duplicate is named 'Name 2', then 'Name 3', skipping names that are taken")
        check(ThemeLibrary.uniqueName("Fresh", existing: taken) == "Fresh"
              && ThemeLibrary.uniqueName("Sunset", existing: taken) == "Sunset 2"
              && ThemeLibrary.cleanName("  A\nB  ") == "A B" && ThemeLibrary.cleanName("   ") == "Custom Theme"
              && ThemeLibrary.cleanName(String(repeating: "x", count: 200)).count == ThemeLibrary.maxNameLength,
              "names are unique, one line, trimmed and never empty or endless")

        // Round trip
        var t = Theme()
        t.name = "Round Trip"
        t.background = .gradient; t.color1 = RGBA(hex: 0x112233, a: 0.8); t.color2 = RGBA(hex: 0xAABBCC, a: 0.5)
        t.showBorder = false; t.borderWidth = 2; t.cornerRadius = 0.1; t.shadow = false
        t.iconMode = .tinted; t.iconTint = RGBA(hex: 0xFF8800); t.iconSaturation = 1.4; t.iconBrightness = -0.2
        t.iconOpacity = 0.7; t.iconShape = .circle; t.iconReflection = true; t.iconShadowStyle = .glow
        t.autoIndicator = false; t.indicatorColor = RGBA(hex: 0x00FF00, a: 0.5); t.accent = RGBA(hex: 0xFF2BD6)
        t.text = .dark; t.tileBackgrounds = false
        let data = ThemeLibrary.export(t)
        guard case .success(let back) = ThemeLibrary.importTheme(from: data, existingNames: []) else {
            check(false, "an exported theme imports again"); return
        }
        var same = back
        same.id = t.id
        check(same == t, "export then import gives the same theme, every field")
        check(back.id != t.id && UUID(uuidString: back.id) != nil && !back.isPreset,
              "an imported theme gets a new id, so an import never overwrites the original")
        check((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?[ThemeLibrary.formatKey] as? Int == 1,
              "a theme file is JSON with a format marker")
        if case .success(let again) = ThemeLibrary.importTheme(from: data, existingNames: ["Round Trip"]) {
            check(again.name == "Round Trip 2" && again.id != back.id, "importing the same file twice makes 'Name 2', not a clash")
        } else { check(false, "importing a file twice works") }
        if case .success(let preset) = ThemeLibrary.importTheme(from: ThemeLibrary.export(Theme.presets[4]), existingNames: store.themeNames) {
            check(!preset.isPreset && preset.name == "Midnight 2" && preset.background == .solid,
                  "an exported preset imports as a custom theme, never as the preset")
        } else { check(false, "a preset can be exported and imported") }

        // Tolerant and defensive decoding
        let sparse = #"{"name":"Sparse","background":"gradient","color1":{"r":1,"g":0,"b":0,"a":1},"future":{"x":1},"iconShape":"hexagon","cornerRadius":"wide"}"#
        if case .success(let s) = ThemeLibrary.importTheme(from: Data(sparse.utf8), existingNames: []) {
            let d = Theme()
            check(s.name == "Sparse" && s.background == .gradient && s.color1 == RGBA(1, 0, 0, 1)
                  && s.iconShape == d.iconShape && s.cornerRadius == d.cornerRadius && s.accent == d.accent
                  && s.color2 == d.color2 && s.showBorder == d.showBorder,
                  "a bare theme with missing, unknown and wrongly typed fields imports with defaults for the gaps")
        } else { check(false, "a sparse theme file imports") }
        let wild = #"{"dockdockTheme":1,"theme":{"name":"Wild","borderWidth":900,"cornerRadius":-4,"iconOpacity":0,"iconSaturation":50,"color1":{"r":9,"g":-1,"b":0.5,"a":3}}}"#
        if case .success(let w) = ThemeLibrary.importTheme(from: Data(wild.utf8), existingNames: []) {
            check(w.borderWidth == ThemeLibrary.borderWidth.upperBound && w.cornerRadius == 0
                  && w.iconOpacity == ThemeLibrary.iconOpacity.lowerBound && w.iconSaturation == ThemeLibrary.saturation.upperBound
                  && w.color1 == RGBA(1, 0, 0.5, 1),
                  "out-of-range numbers and colours are clamped on import")
        } else { check(false, "a theme with wild numbers imports, clamped") }
        func failure(_ s: String) -> ThemeImportError? {
            if case .failure(let e) = ThemeLibrary.importTheme(from: Data(s.utf8), existingNames: []) { return e }
            return nil
        }
        check(failure("not json at all") == .notJSON && failure("[1,2,3]") == .notJSON
              && failure(#"{"hello":"world"}"#) == .notATheme && failure(#"{"theme":"x"}"#) == .notATheme
              && failure("{}") == .notATheme,
              "files that aren't themes are refused with a reason")
        check(ThemeLibrary.importTheme(from: Data(count: ThemeLibrary.maxFileSize + 1), existingNames: []) == .failure(.tooLarge),
              "an oversized file is refused before it is parsed")
        let blank = #"{"name":"  \n ","accent":{"r":0,"g":1,"b":0,"a":0.2}}"#
        if case .success(let b) = ThemeLibrary.importTheme(from: Data(blank.utf8), existingNames: []) {
            check(b.name == "Imported Theme" && b.accent.a == 1, "a blank name becomes 'Imported Theme'; the accent is always opaque")
        } else { check(false, "a theme without a name imports") }

        // Files on disk
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dockdock-themes-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("x." + ThemeLibrary.fileExtension)
        try? ThemeLibrary.export(t).write(to: file)
        let missing = dir.appendingPathComponent("nope." + ThemeLibrary.fileExtension)
        check(ThemeLibrary.importTheme(at: missing, existingNames: []) == .failure(.unreadable)
              && ThemeLibrary.fileType.preferredFilenameExtension == ThemeLibrary.fileExtension,
              "a missing file is reported as unreadable; the file type is .dockdocktheme")

        // Store: presets are protected, custom themes are editable and shared with the docks that show them
        store.config.settings.customThemes = []
        let dockID = store.config.docks[0].id
        let imported = store.importTheme(at: file, applyTo: dockID)
        guard case .success(let mine) = imported else { check(false, "importing a file into the library works"); return }
        check(store.customTheme(mine.id) != nil && store.dock(dockID).theme.id == mine.id && store.config.settings.customThemes.count == 1,
              "importing from a file adds a custom theme and switches the dock to it")
        var edited = mine
        edited.cornerRadius = 0.05; edited.name = "Mine"
        store.saveTheme(edited)
        check(store.customTheme(mine.id)?.cornerRadius == 0.05 && store.dock(dockID).theme.cornerRadius == 0.05
              && store.dock(dockID).theme.name == "Mine" && store.config.settings.customThemes.count == 1,
              "saving a custom theme updates it in place and the docks showing it")

        let preset = Theme.presets[0]
        let beforePresets = Theme.presets
        var hacked = preset
        hacked.accent = RGBA(1, 0, 0)
        let savedHack = store.saveTheme(hacked)
        check(Theme.presets == beforePresets && !savedHack.isPreset && savedHack.id != preset.id
              && savedHack.name == "Liquid Glass 2"
              && store.customTheme(preset.id) == nil && store.config.settings.customThemes.count == 2,
              "saving a changed preset never touches it: the result is a new custom theme")
        let beforeDelete = store.config.settings.customThemes
        store.deleteTheme(preset.id)
        store.renameTheme(preset.id, to: "Renamed")
        check(store.config.settings.customThemes == beforeDelete && Theme.presets[0].name == "Liquid Glass",
              "presets can't be deleted or renamed")
        let dup = store.duplicateTheme(preset)
        check(dup.name == "Liquid Glass 3" && !dup.isPreset && dup.id != preset.id && store.customTheme(dup.id) != nil
              && store.duplicateTheme(preset).name == "Liquid Glass 4",
              "a preset can be duplicated; the copy is a custom theme with the next free 'Name N'")
        let clash = store.saveTheme({ var c = mine; c.id = UUID().uuidString; c.name = "Mine"; return c }())
        check(clash.name == "Mine 2", "saving under a taken name gets a counter instead of a clash")

        store.renameTheme(mine.id, to: "  Renamed Mine ")
        check(store.customTheme(mine.id)?.name == "Renamed Mine" && store.dock(dockID).theme.name == "Renamed Mine",
              "renaming a custom theme renames it for the docks showing it too")
        store.deleteTheme(mine.id)
        check(store.customTheme(mine.id) == nil && store.dock(dockID).theme.id == Theme.presets[0].id,
              "deleting a custom theme removes it and sends the docks showing it back to Liquid Glass")

        // The editor's session: New starts from the selected theme with its own id; Edit of a saved theme is not new
        let new = ThemeEditSession.new(from: preset, store: store)
        let edit = ThemeEditSession.edit(dup, store: store)
        check(new.isNew && new.start.id != preset.id && !new.start.isPreset && new.start.accent == preset.accent
              && new.start.name == "Liquid Glass 5" && !edit.isNew && edit.start.id == dup.id,
              "New Theme starts from the selected theme as an unsaved copy; Edit opens the saved one")
    }
}
