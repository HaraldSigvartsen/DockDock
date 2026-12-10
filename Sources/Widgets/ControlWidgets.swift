import AppKit
import Carbon
import CoreAudio
import SwiftUI

// One-click controls, in the spirit of toggle apps (One Switch, OnlySwitch) and the Windows taskbar:
//   - Mic Mute        – mute the microphone for calls
//   - Sound Devices   – switch speakers / headphones / microphone
//   - Show Desktop    – hide every app, click again to bring them back
//   - Eject           – eject external disks, disk images and network drives
//   - Keyboard Layout – see and switch the keyboard layout
// None of them needs a new permission. Gallery previews (ctx.interactive == false) read nothing and start nothing.

fileprivate func cwOpenSettings(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
}

/// A square control tile: symbol over a short label, tinted when `on`.
struct CWFace: View {
    let ctx: WidgetContext
    let symbol: String
    let label: String
    var on = false
    var color: Color? = nil

    var body: some View {
        let s = ctx.size
        let tint = color ?? (on ? ctx.accent : Color.primary)
        VStack(spacing: s * 0.05) {
            Image(systemName: symbol)
                .font(.system(size: s * 0.3, weight: .medium))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(height: s * 0.34)
            Text(label)
                .font(.system(size: s * 0.16, weight: .semibold, design: .rounded))
                .foregroundStyle(on || color != nil ? tint : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .padding(.horizontal, s * 0.06)
        }
        .tile(width: s, height: s, enabled: ctx.tiles)
        .background {
            if on || color != nil {
                RoundedRectangle(cornerRadius: s * 0.24, style: .continuous).fill(tint.opacity(0.15))
            }
        }
    }
}

// MARK: - Core Audio helpers

enum CWAudio {
    struct Device: Identifiable, Equatable {
        let id: AudioDeviceID
        let name: String
        let transport: UInt32
        let outputs: Int
        let inputs: Int
    }

    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: element)
    }

    static func get<T>(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                       element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain, _ fallback: T) -> T {
        var addr = address(sel, scope, element)
        guard AudioObjectHasProperty(obj, &addr) else { return fallback }
        var value = fallback
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, $0) }
        return status == noErr ? value : fallback
    }

    @discardableResult
    static func set<T>(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                       element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain, _ value: T) -> Bool {
        var addr = address(sel, scope, element)
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(obj, &addr), AudioObjectIsPropertySettable(obj, &addr, &settable) == noErr, settable.boolValue else { return false }
        var v = value
        return withUnsafePointer(to: &v) { AudioObjectSetPropertyData(obj, &addr, 0, nil, UInt32(MemoryLayout<T>.size), $0) } == noErr
    }

    static func name(_ id: AudioDeviceID) -> String {
        var addr = address(kAudioObjectPropertyName)
        var cf: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &cf) == noErr, let s = cf?.takeRetainedValue() else { return "" }
        return s as String
    }

    static func channels(_ id: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var addr = address(kAudioDevicePropertyStreamConfiguration, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    static func devices() -> [Device] {
        var addr = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            if get(id, kAudioDevicePropertyIsHidden, UInt32(0)) != 0 { return nil }
            let d = Device(id: id, name: name(id), transport: get(id, kAudioDevicePropertyTransportType, UInt32(0)),
                           outputs: channels(id, scope: kAudioObjectPropertyScopeOutput),
                           inputs: channels(id, scope: kAudioObjectPropertyScopeInput))
            return d.outputs + d.inputs > 0 ? d : nil
        }
    }

    static func defaultDevice(input: Bool) -> AudioDeviceID {
        get(system, input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice, AudioDeviceID(0))
    }

    @discardableResult
    static func setDefaultDevice(_ id: AudioDeviceID, input: Bool) -> Bool {
        set(system, input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice, id)
    }

    /// Built-in output with headphones plugged into the jack reports the 'hdpn' data source.
    static func usesHeadphoneJack(_ id: AudioDeviceID) -> Bool {
        get(id, kAudioDevicePropertyDataSource, scope: kAudioObjectPropertyScopeOutput, UInt32(0)) == 0x6864_706E // 'hdpn'
    }

    // Microphone mute: the device's own mute switch when it has one, otherwise its input volume.
    static func inputMuteSupported(_ id: AudioDeviceID) -> Bool {
        var addr = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput)
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(id, &addr) && AudioObjectIsPropertySettable(id, &addr, &settable) == noErr && settable.boolValue
    }

    static func inputMuted(_ id: AudioDeviceID) -> Bool {
        get(id, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeInput, UInt32(0)) != 0
    }

    static func setInputMuted(_ id: AudioDeviceID, _ muted: Bool) -> Bool {
        set(id, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeInput, UInt32(muted ? 1 : 0))
    }

    /// Input volume 0…1, from the main element or else the first channel.
    static func inputVolume(_ id: AudioDeviceID) -> Float? {
        for el: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1] {
            let v = get(id, kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeInput, element: el, Float(-1))
            if v >= 0 { return v }
        }
        return nil
    }

    static func setInputVolume(_ id: AudioDeviceID, _ v: Float) -> Bool {
        let value = min(1, max(0, v))
        if set(id, kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeInput, value) { return true }
        var any = false
        for ch in 1...max(1, channels(id, scope: kAudioObjectPropertyScopeInput)) {
            any = set(id, kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeInput, element: AudioObjectPropertyElement(ch), value) || any
        }
        return any
    }

    /// Calls `change` on the main queue when devices are added/removed or the default output/input changes.
    static func observe(_ change: @escaping () -> Void) {
        for sel in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice] {
            var addr = address(sel)
            AudioObjectAddPropertyListenerBlock(system, &addr, DispatchQueue.main) { _, _ in change() }
        }
    }

    /// "MacBook Pro-høyttalere" → "Høyttalere", "Alex’s AirPods Pro" → "AirPods Pro".
    static func shortName(_ name: String) -> String {
        var n = name
        for sep in ["’s ", "'s "] {
            if let r = n.range(of: sep), r.lowerBound > n.startIndex { n = String(n[r.upperBound...]) }
        }
        for mac in ["MacBook Pro", "MacBook Air", "MacBook", "iMac", "Mac mini", "Mac Studio", "Mac Pro"] {
            if n.hasPrefix(mac + " ") || n.hasPrefix(mac + "-") {
                let rest = n.dropFirst(mac.count + 1).trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty { n = rest.prefix(1).uppercased() + rest.dropFirst() }
                break
            }
        }
        return n
    }

    static func symbol(_ d: Device?, input: Bool) -> String {
        guard let d else { return input ? "mic" : "speaker.wave.2" }
        let lower = d.name.lowercased()
        if lower.contains("airpods max") { return "airpodsmax" }
        if lower.contains("airpods pro") { return "airpodspro" }
        if lower.contains("airpods") { return "airpods" }
        switch d.transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return input ? "mic" : "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return "display"
        case kAudioDeviceTransportTypeAirPlay:
            return "airplayaudio"
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate:
            return "waveform"
        case kAudioDeviceTransportTypeBuiltIn:
            if input { return "laptopcomputer" }
            return usesHeadphoneJack(d.id) ? "headphones" : "laptopcomputer"
        default:
            return input ? "mic" : "hifispeaker"
        }
    }
}

/// Audio device state shared by Mic Mute and Sound Devices.
final class CWAudioModel: ObservableObject {
    static let shared = CWAudioModel()
    @Published private(set) var devices: [CWAudio.Device] = []
    @Published private(set) var output: AudioDeviceID = 0
    @Published private(set) var input: AudioDeviceID = 0
    @Published private(set) var micMuted = false
    private var timer: PresenceTimer?
    private static let savedVolumeKey = "micMute.savedVolume"

    private init() {
        refresh()
        CWAudio.observe { [weak self] in self?.refresh() }
        // Mute can also change in System Settings or in a call app; a cheap read every 2 s keeps the tile honest.
        timer = PresenceTimer(interval: 2) { [weak self] in self?.readMute() }
    }

    func refresh() {
        devices = CWAudio.devices()
        output = CWAudio.defaultDevice(input: false)
        input = CWAudio.defaultDevice(input: true)
        readMute()
    }

    var outputs: [CWAudio.Device] { devices.filter { $0.outputs > 0 } }
    var inputs: [CWAudio.Device] { devices.filter { $0.inputs > 0 } }
    var outputDevice: CWAudio.Device? { devices.first { $0.id == output } }
    var inputDevice: CWAudio.Device? { devices.first { $0.id == input } }

    func select(_ id: AudioDeviceID, input isInput: Bool) {
        CWAudio.setDefaultDevice(id, input: isInput)
        refresh()
    }

    private func readMute() {
        guard input != 0 else { if micMuted { micMuted = false }; return }
        let muted = CWAudio.inputMuteSupported(input) ? CWAudio.inputMuted(input) : (CWAudio.inputVolume(input) ?? 1) < 0.005
        if muted != micMuted { micMuted = muted }
    }

    func toggleMic() { setMic(muted: !micMuted) }

    func setMic(muted: Bool) {
        guard input != 0 else { return }
        if CWAudio.inputMuteSupported(input) {
            _ = CWAudio.setInputMuted(input, muted)
        } else if muted {
            // No mute switch: remember the level, then turn it down to zero.
            if let v = CWAudio.inputVolume(input), v > 0.005 { UserDefaults.standard.set(Double(v), forKey: Self.savedVolumeKey) }
            _ = CWAudio.setInputVolume(input, 0)
        } else {
            let saved = UserDefaults.standard.object(forKey: Self.savedVolumeKey) as? Double ?? 0.75
            _ = CWAudio.setInputVolume(input, Float(saved))
        }
        readMute()
        NSSound(named: muted ? "Pop" : "Tink")?.play()
    }
}

// MARK: - 1. Mic Mute

struct MicMuteWidget: View {
    let ctx: WidgetContext

    var body: some View {
        if ctx.interactive { Live(ctx: ctx) } else { CWFace(ctx: ctx, symbol: "mic.fill", label: "Mic On") }
    }

    private struct Live: View {
        let ctx: WidgetContext
        @ObservedObject var m = CWAudioModel.shared
        var body: some View {
            let noMic = m.input == 0
            CWFace(ctx: ctx, symbol: noMic ? "mic.slash" : (m.micMuted ? "mic.slash.fill" : "mic.fill"),
                   label: noMic ? "No Mic" : (m.micMuted ? "Muted" : "Mic On"),
                   color: m.micMuted ? .red : nil)
                .onTapGesture { m.toggleMic() }
                .help(noMic ? "No microphone found" : (m.micMuted ? "Microphone is muted – click to unmute" : "Click to mute the microphone"))
        }
    }
}

struct MicMuteWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = CWAudioModel.shared
    var body: some View {
        Button(m.micMuted ? "Unmute Microphone" : "Mute Microphone") { m.toggleMic() }
        if let d = m.inputDevice { Text("Microphone: \(d.name)") }
        Button("Sound Settings…") { cwOpenSettings("com.apple.Sound-Settings.extension") }
    }
}

// MARK: - 2. Sound Devices

struct SoundDevicesWidget: View {
    let ctx: WidgetContext

    var body: some View {
        if ctx.interactive {
            Live(ctx: ctx)
        } else {
            CWFace(ctx: ctx, symbol: "headphones", label: "Headphones")
        }
    }

    private struct Live: View {
        let ctx: WidgetContext
        @ObservedObject var m = CWAudioModel.shared
        var body: some View {
            let d = m.outputDevice
            CWFace(ctx: ctx, symbol: CWAudio.symbol(d, input: false), label: d.map { CWAudio.shortName($0.name) } ?? "No Output")
                .onTapGesture { ctx.openPopover() }
                .help(d.map { "Sound output: \($0.name) – click to switch" } ?? "Choose where sound plays")
        }
    }
}

struct SoundDevicesWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = CWAudioModel.shared
    var body: some View {
        Menu("Output") {
            ForEach(m.outputs) { d in
                Toggle(d.name, isOn: Binding(get: { d.id == m.output }, set: { _ in m.select(d.id, input: false) }))
            }
        }
        Menu("Input") {
            ForEach(m.inputs) { d in
                Toggle(d.name, isOn: Binding(get: { d.id == m.input }, set: { _ in m.select(d.id, input: true) }))
            }
        }
        Button("Sound Settings…") { cwOpenSettings("com.apple.Sound-Settings.extension") }
    }
}

struct SoundDevicesWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = CWAudioModel.shared
    @ObservedObject var volume = VolumeModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "hifispeaker.2").foregroundStyle(ctx.accent)
                Text("Sound").font(.headline)
                Spacer()
                Button("Settings…") { cwOpenSettings("com.apple.Sound-Settings.extension"); ctx.closePopover() }
                    .buttonStyle(.link).font(.system(size: 12))
            }
            HStack(spacing: 8) {
                Button { volume.toggleMute() } label: {
                    Image(systemName: volume.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 18)
                }
                .buttonStyle(.plain)
                .help(volume.muted ? "Unmute" : "Mute")
                Slider(value: Binding(get: { volume.volume }, set: { volume.set($0) }), in: 0...1)
                    .controlSize(.small)
            }
            section("Output", devices: m.outputs, selected: m.output, input: false)
            section("Input", devices: m.inputs, selected: m.input, input: true)
        }
        .padding(14)
        .frame(width: 290)
        .onAppear { m.refresh(); volume.read() }
    }

    @ViewBuilder private func section(_ title: String, devices: [CWAudio.Device], selected: AudioDeviceID, input: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 6)
            if devices.isEmpty {
                Text("None found").font(.system(size: 12)).foregroundStyle(.tertiary).padding(6)
            }
            ForEach(devices) { d in
                let on = d.id == selected
                Button { m.select(d.id, input: input) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: CWAudio.symbol(d, input: input))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(on ? Color.white : Color.primary)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(on ? ctx.accent : Color.primary.opacity(0.08)))
                        Text(d.name).font(.system(size: 13)).lineLimit(1)
                        Spacer(minLength: 0)
                        if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(ctx.accent) }
                    }
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - 3. Show Desktop

final class CWShowDesktopModel: ObservableObject {
    static let shared = CWShowDesktopModel()
    /// Apps this widget hid; non-empty means "the desktop is showing".
    @Published private(set) var hidden: [pid_t] = []
    private var frontmost: pid_t?

    struct AppInfo { let pid: pid_t; let regular: Bool; let isHidden: Bool }

    /// The apps to hide: visible, regular (Dock-icon) apps other than DockDock itself.
    static func toHide(_ apps: [AppInfo], selfPID: pid_t) -> [pid_t] {
        apps.filter { $0.regular && !$0.isHidden && $0.pid != selfPID }.map(\.pid)
    }

    private init() {
        // If the user brings back one of the hidden apps themselves, the desktop is no longer "showing".
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didUnhideApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  self.hidden.contains(app.processIdentifier) else { return }
            self.hidden = []
        }
    }

    var showing: Bool { !hidden.isEmpty }

    func toggle() { showing ? restore() : showDesktop() }

    func showDesktop() {
        let apps = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        let info = apps.map { AppInfo(pid: $0.processIdentifier, regular: $0.activationPolicy == .regular, isHidden: $0.isHidden) }
        let pids = Self.toHide(info, selfPID: ProcessInfo.processInfo.processIdentifier)
        guard !pids.isEmpty else { return }
        frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        hidden = pids
        for app in apps where pids.contains(app.processIdentifier) { app.hide() }
    }

    func restore() {
        let pids = hidden
        hidden = []
        for pid in pids { NSRunningApplication(processIdentifier: pid)?.unhide() }
        if let f = frontmost, let app = NSRunningApplication(processIdentifier: f) { app.activate() }
        frontmost = nil
    }
}

struct ShowDesktopWidget: View {
    let ctx: WidgetContext

    var body: some View {
        if ctx.interactive {
            Live(ctx: ctx)
        } else {
            CWFace(ctx: ctx, symbol: "macwindow.on.rectangle", label: "Desktop")
        }
    }

    private struct Live: View {
        let ctx: WidgetContext
        @ObservedObject var m = CWShowDesktopModel.shared
        var body: some View {
            CWFace(ctx: ctx, symbol: m.showing ? "rectangle.dashed" : "macwindow.on.rectangle",
                   label: m.showing ? "Restore" : "Desktop", on: m.showing)
                .onTapGesture { m.toggle() }
                .help(m.showing ? "Bring the hidden apps back" : "Hide all apps to show the desktop – click again to bring them back")
        }
    }
}

struct ShowDesktopWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = CWShowDesktopModel.shared
    var body: some View {
        Button(m.showing ? "Bring Apps Back" : "Show Desktop") { m.toggle() }
    }
}

// MARK: - 4. Eject

struct CWVolume: Identifiable, Equatable {
    var id: String { url.path }
    let url: URL
    let name: String
    let network: Bool
}

final class CWEjectModel: ObservableObject {
    static let shared = CWEjectModel()
    @Published private(set) var volumes: [CWVolume] = []
    @Published private(set) var ejecting: Set<String> = []
    @Published var message: String?

    private static let keys: [URLResourceKey] = [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeLocalizedNameKey,
                                                 .volumeIsLocalKey, .volumeIsRootFileSystemKey, .volumeIsBrowsableKey]

    private init() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
        refresh()
    }

    /// External disks, disk images and network drives that Finder would show an eject button for.
    static func ejectable() -> [CWVolume] {
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { u in
            guard let v = try? u.resourceValues(forKeys: Set(keys)) else { return nil }
            if v.volumeIsRootFileSystem == true || v.volumeIsBrowsable == false || u.path.hasPrefix("/System/Volumes") { return nil }
            let network = v.volumeIsLocal == false
            guard network || v.volumeIsEjectable == true || v.volumeIsRemovable == true || v.volumeIsInternal == false else { return nil }
            return CWVolume(url: u, name: v.volumeLocalizedName ?? u.lastPathComponent, network: network)
        }
    }

    private let queue = DispatchQueue(label: "dockdock.widget.eject", qos: .utility)

    /// Off the main thread: asking an unreachable network share about itself can take many seconds, and the dock must
    /// never wait for that.
    func refresh() {
        queue.async {
            let list = Self.ejectable()
            DispatchQueue.main.async { if list != self.volumes { self.volumes = list } }
        }
    }

    func eject(_ v: CWVolume) {
        guard !ejecting.contains(v.id) else { return }
        ejecting.insert(v.id)
        message = nil
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: String?
            do { try NSWorkspace.shared.unmountAndEjectDevice(at: v.url) } catch {
                failure = "“\(v.name)” couldn’t be ejected. An app may still be using it."
            }
            DispatchQueue.main.async {
                self.ejecting.remove(v.id)
                if let failure { self.message = failure; NSSound.beep() }
                self.refresh()
            }
        }
    }

    func ejectAll() { volumes.forEach(eject) }
}

struct EjectWidget: View {
    let ctx: WidgetContext

    var body: some View {
        if ctx.interactive { Live(ctx: ctx) } else { face(count: 1) }
    }

    fileprivate func face(count: Int) -> some View {
        let s = ctx.size
        return CWFace(ctx: ctx, symbol: "eject.fill", label: count == 0 ? "No Disks" : (count == 1 ? "1 Disk" : "\(count) Disks"))
            .opacity(count == 0 ? 0.55 : 1)
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: s * 0.17, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(minWidth: s * 0.28, minHeight: s * 0.28)
                        .background(Circle().fill(ctx.accent))
                        .offset(x: s * 0.04, y: -s * 0.04)
                }
            }
    }

    private struct Live: View {
        let ctx: WidgetContext
        @ObservedObject var m = CWEjectModel.shared
        var body: some View {
            EjectWidget(ctx: ctx).face(count: m.volumes.count)
                .onTapGesture { m.refresh(); ctx.openPopover() }
                .help(m.volumes.isEmpty ? "No external disks" : "Eject " + m.volumes.map(\.name).joined(separator: ", "))
        }
    }
}

struct EjectWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = CWEjectModel.shared
    var body: some View {
        if m.volumes.isEmpty {
            Text("No external disks")
        } else {
            ForEach(m.volumes) { v in Button("Eject “\(v.name)”") { m.eject(v) } }
            if m.volumes.count > 1 { Button("Eject All") { m.ejectAll() } }
        }
    }
}

struct EjectWidgetPopover: View {
    let ctx: WidgetContext
    @ObservedObject var m = CWEjectModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "eject.fill").foregroundStyle(ctx.accent)
                Text("Eject").font(.headline)
                Spacer()
                if m.volumes.count > 1 {
                    Button("Eject All") { m.ejectAll() }.buttonStyle(.link).font(.system(size: 12))
                }
            }
            if m.volumes.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "externaldrive.badge.checkmark").font(.system(size: 26)).foregroundStyle(ctx.accent)
                    Text("No external disks").foregroundStyle(.secondary)
                    Text("USB drives, SD cards, disk images and network drives show up here.")
                        .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 90)
            } else {
                VStack(spacing: 4) {
                    ForEach(m.volumes) { v in row(v) }
                }
            }
            if let msg = m.message {
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(width: 290)
        .onAppear { m.refresh() }
    }

    private func row(_ v: CWVolume) -> some View {
        HStack(spacing: 9) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: v.url.path))
                .resizable().frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(v.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(v.network ? "Network drive" : v.url.path).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if m.ejecting.contains(v.id) {
                ProgressView().controlSize(.small)
            } else {
                Button { m.eject(v) } label: { Image(systemName: "eject.circle.fill").font(.system(size: 18)) }
                    .buttonStyle(.plain)
                    .foregroundStyle(ctx.accent)
                    .help("Eject “\(v.name)”")
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { NSWorkspace.shared.open(v.url) }
    }
}

// MARK: - 5. Keyboard Layout

struct CWInputSource: Identifiable, Equatable {
    let id: String
    let name: String
    let languages: [String]
    var code: String { CWInputSource.code(id: id, name: name, languages: languages) }

    /// A short badge: country for common layouts ("NO", "US", "GB"), otherwise the language.
    static func code(id: String, name: String, languages: [String]) -> String {
        let key = id.components(separatedBy: ".").last ?? id
        let known: [String: String] = [
            "ABC": "ABC", "US": "US", "USExtended": "US", "USInternational-PC": "US", "British": "GB", "British-PC": "GB",
            "Norwegian": "NO", "NorwegianExtended": "NO", "Norwegian-Sami-PC": "SE", "Swedish": "SE", "Swedish-Pro": "SE",
            "Danish": "DK", "Finnish": "FI", "German": "DE", "French": "FR", "Spanish": "ES", "Italian": "IT", "Dutch": "NL",
            "Polish": "PL", "PolishPro": "PL", "Dvorak": "DV", "Colemak": "CM", "Icelandic": "IS", "Ukrainian": "UA", "Russian": "RU",
        ]
        if let k = known[key] { return k }
        if let lang = languages.first, !lang.isEmpty { return String(lang.prefix(2)).uppercased() }
        return String(name.prefix(2)).uppercased()
    }
}

final class CWInputSourceModel: ObservableObject {
    static let shared = CWInputSourceModel()
    @Published private(set) var sources: [CWInputSource] = []
    @Published private(set) var current: String = ""

    private init() {
        refresh()
        let dnc = DistributedNotificationCenter.default()
        for name in [kTISNotifySelectedKeyboardInputSourceChanged as String, kTISNotifyEnabledKeyboardInputSourcesChanged as String] {
            dnc.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
    }

    private static func prop(_ s: TISInputSource, _ key: CFString) -> AnyObject? {
        TISGetInputSourceProperty(s, key).map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() }
    }

    /// Enabled, selectable keyboard layouts and input modes (not palettes like Emoji & Symbols).
    static func enabledSources() -> [(info: CWInputSource, ref: TISInputSource)] {
        let filter = [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else { return [] }
        return list.compactMap { s in
            guard (prop(s, kTISPropertyInputSourceIsSelectCapable) as? Bool) == true,
                  (prop(s, kTISPropertyInputSourceIsEnabled) as? Bool) != false,
                  let id = prop(s, kTISPropertyInputSourceID) as? String else { return nil }
            let type = prop(s, kTISPropertyInputSourceType) as? String
            guard type == (kTISTypeKeyboardLayout as String) || type == (kTISTypeKeyboardInputMode as String) else { return nil }
            let info = CWInputSource(id: id, name: prop(s, kTISPropertyLocalizedName) as? String ?? id,
                                     languages: prop(s, kTISPropertyInputSourceLanguages) as? [String] ?? [])
            return (info, s)
        }
    }

    static func currentID() -> String {
        guard let s = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return "" }
        return prop(s, kTISPropertyInputSourceID) as? String ?? ""
    }

    func refresh() {
        let list = Self.enabledSources().map(\.info)
        if list != sources { sources = list }
        let c = Self.currentID()
        if c != current { current = c }
    }

    var currentSource: CWInputSource? { sources.first { $0.id == current } }

    func select(_ id: String) {
        guard let ref = Self.enabledSources().first(where: { $0.info.id == id })?.ref else { return }
        TISSelectInputSource(ref)
        refresh()
    }

    /// Next layout in the list; with only one layout there is nothing to switch, so open the settings.
    func cycle() {
        guard sources.count > 1 else {
            cwOpenSettings("com.apple.Keyboard-Settings.extension")
            return
        }
        let i = sources.firstIndex { $0.id == current } ?? -1
        select(sources[(i + 1) % sources.count].id)
    }
}

struct InputSourceWidget: View {
    let ctx: WidgetContext

    var body: some View {
        if ctx.interactive {
            Live(ctx: ctx)
        } else {
            face(code: "NO", name: "Norwegian")
        }
    }

    fileprivate func face(code: String, name: String) -> some View {
        let s = ctx.size
        return VStack(spacing: s * 0.04) {
            Text(code)
                .font(.system(size: s * (code.count > 2 ? 0.2 : 0.26), weight: .bold, design: .rounded))
                .foregroundStyle(ctx.accent)
                .frame(width: s * 0.56, height: s * 0.38)
                .background(RoundedRectangle(cornerRadius: s * 0.08, style: .continuous).strokeBorder(ctx.accent, lineWidth: max(1, s * 0.03)))
            Text(name)
                .font(.system(size: s * 0.15, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.55)
                .padding(.horizontal, s * 0.06)
        }
        .tile(width: s, height: s, enabled: ctx.tiles)
    }

    private struct Live: View {
        let ctx: WidgetContext
        @ObservedObject var m = CWInputSourceModel.shared
        var body: some View {
            let cur = m.currentSource
            InputSourceWidget(ctx: ctx).face(code: cur?.code ?? "?", name: cur?.name ?? "Keyboard")
                .onTapGesture { m.cycle() }
                .help(m.sources.count > 1 ? "Keyboard: \(cur?.name ?? "") – click to switch to the next layout"
                                          : "Only one keyboard layout is turned on – click to add more in Keyboard settings")
        }
    }
}

struct InputSourceWidgetMenu: View {
    let ctx: WidgetContext
    @ObservedObject var m = CWInputSourceModel.shared
    var body: some View {
        ForEach(m.sources) { s in
            Toggle("\(s.name)  (\(s.code))", isOn: Binding(get: { s.id == m.current }, set: { _ in m.select(s.id) }))
        }
        Button("Keyboard Settings…") { cwOpenSettings("com.apple.Keyboard-Settings.extension") }
    }
}
