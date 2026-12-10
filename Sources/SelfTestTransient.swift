import AppKit

/// Self-test checks for the transient surfaces (popovers, the fan, previews). Events are built here and handed to
/// the handlers directly: nothing is posted to the system.
final class TestPopoverWindow: NSPanel {}

enum SelfTestTransient {
    static func run(_ app: AppDelegate, _ check: (Bool, String) -> Void) {
        typealias R = TransientRules
        let dock = R.dockPanelName
        // Which window an event landed in.
        check(R.classify(chain: []) == .none && R.classify(chain: [dock]) == .dockPanel
              && R.classify(chain: ["_NSPopoverWindow", dock]) == .popover
              && R.classify(chain: ["_NSPopoverWindow", "_NSPopoverWindow", dock]) == .popover
              && R.classify(chain: ["_NSPopoverWindow"]) == .popover
              && R.classify(chain: ["_NSPopoverWindow", "SwiftUI.AppKitWindow"]) == .other
              && R.classify(chain: ["NSPopupMenuWindow"]) == .menu
              && R.classify(chain: ["NSWindow"]) == .other && R.classify(chain: ["NSAlert"]) == .other,
              "transient: popovers (and popovers inside them) and menus are told apart from Settings, alerts and docks")
        // What to do about it.
        func v(_ i: TransientInput, _ w: TransientWindow, modal: Bool = false) -> TransientVerdict { R.verdict(i, in: w, modal: modal) }
        let left = TransientInput.click(left: true, control: false)
        check(v(left, .none) == .close && v(left, .other) == .close
              && v(left, .popover) == .keep && v(left, .owned) == .keep && v(left, .menu) == .keep
              && v(left, .dockPanel) == .closeUnlessHandled
              && v(.click(left: false, control: false), .dockPanel) == .close
              && v(.click(left: true, control: true), .dockPanel) == .close
              && v(.escape, .none) == .close && v(.escape, .popover) == .close
              && v(left, .none, modal: true) == .keep && v(.escape, .popover, modal: true) == .keep,
              "transient: a click outside closes, a click inside stays, a click on the dock waits for its icon, a modal panel is not 'outside'")
        check(R.popoverStillValid("widget-ABC", entryIDs: ["X", "ABC"]) && R.popoverStillValid("folder-ABC", entryIDs: ["ABC"])
              && !R.popoverStillValid("widget-ABC", entryIDs: ["X"]) && !R.popoverStillValid("add", entryIDs: ["add-button", "add"])
              && !R.popoverStillValid("", entryIDs: [""]),
              "transient: a popover whose tile is gone (or that no tile draws, like the old 'add') is no longer valid")

        // One dismissal: starts and stops its monitors, and a click on the dock closes unless the icon reacted.
        let baseline = TransientDismissal.live
        var closed: [TransientReason] = []
        var changes = 0
        let d = TransientDismissal(label: "test", dockClicks: .afterClick(changes: { changes }), dismiss: { closed.append($0) })
        d.start(); d.start()
        check(TransientDismissal.live == baseline + 1 && d.running, "transient: starting twice installs the monitors once")
        d.apply(.closeUnlessHandled, reason: .click)
        d.resolvePending()
        check(closed == [.click] && !d.hasPendingClick, "transient: a click on the dock that changed nothing closes the popover")
        closed = []
        d.apply(.closeUnlessHandled, reason: .click)
        changes += 1   // the icon's own tap toggled or switched the popover
        d.resolvePending()
        check(closed.isEmpty, "transient: a click on the icon that toggles or switches the popover is left to the icon (no close and reopen)")
        d.apply(.keep, reason: .click)
        check(closed.isEmpty, "transient: a click inside does nothing")
        d.apply(.close, reason: .escape)
        check(closed == [.escape], "transient: Esc closes")

        // Real windows, made-up events: the dock panel, a popover hanging from it, and no window at all.
        if let c = app.orderedControllers.first {
            func event(_ t: NSEvent.EventType, _ window: NSWindow?, key: UInt16 = 0) -> NSEvent? {
                let n = window?.windowNumber ?? 0
                if t == .keyDown {
                    return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: n, context: nil,
                                            characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: key)
                }
                return NSEvent.mouseEvent(with: t, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: n, context: nil,
                                          eventNumber: 0, clickCount: 1, pressure: 1)
            }
            let popover = TestPopoverWindow(contentRect: NSRect(x: 0, y: 0, width: 50, height: 50), styleMask: [.borderless], backing: .buffered, defer: false)
            c.panel.addChildWindow(popover, ordered: .above)
            defer { c.panel.removeChildWindow(popover); popover.orderOut(nil) }
            closed = []
            changes = 0
            if let inside = event(.leftMouseDown, popover), let onDock = event(.leftMouseDown, c.panel),
               let outside = event(.leftMouseDown, nil), let esc = event(.keyDown, nil, key: 53), let right = event(.rightMouseDown, c.panel),
               let up = event(.leftMouseUp, c.panel) {
                check(d.classify(popover) == .popover && d.classify(c.panel) == .dockPanel && d.classify(nil) == .none,
                      "transient: a popover window hanging from a dock panel is recognised as the popover's own")
                _ = d.handleLocal(inside)
                check(closed.isEmpty && !d.hasPendingClick, "transient: a click inside the popover keeps it open")
                _ = d.handleLocal(onDock)
                check(closed.isEmpty && d.hasPendingClick, "transient: a press on the dock waits for the button to come up")
                _ = d.handleLocal(up)
                d.resolvePending()
                check(closed == [.click], "transient: ... and closes the popover when the icon didn't take the click")
                closed = []
                _ = d.handleLocal(right)
                check(closed == [.click], "transient: a right-click on the dock closes the popover at once")
                closed = []
                _ = d.handleLocal(outside)
                check(closed == [.click], "transient: a click with no window of ours closes it")
                closed = []
                let swallowed = d.handleLocal(esc) == nil
                check(closed == [.escape] && swallowed, "transient: Esc closes the popover and is not passed on")
            } else {
                check(false, "transient: could not build the made-up events")
            }
            d.stop()
            check(TransientDismissal.live == baseline && !d.running, "transient: stopping removes the monitors")

            // The dock's own popover: monitors exist exactly while one is open, and it goes with its tile.
            let item = c.state.entries.compactMap { e -> String? in if case .pinned = e.kind { return e.id } else { return nil } }.first
            c.state.openPopover = nil
            check(TransientDismissal.live == baseline, "transient: no monitors with no popover open")
            c.state.openPopover = "widget-" + (item ?? "none")
            check(TransientDismissal.live == baseline + 1, "transient: a popover opening installs the monitors")
            c.relayout()
            if item != nil { check(c.state.openPopover != nil, "transient: a popover whose tile exists survives a relayout") }
            c.state.openPopover = "widget-" + UUID().uuidString
            c.relayout()
            check(c.state.openPopover == nil && TransientDismissal.live == baseline,
                  "transient: a popover whose tile is gone closes (the dock would stay out for good) and its monitors go")
            c.state.openPopover = "widget-" + (item ?? "none")
            c.closeTransients(.dockHidden)
            check(c.state.openPopover == nil && TransientDismissal.live == baseline,
                  "transient: hiding or removing the dock closes what hangs off it")
            // One popover at a time across docks.
            let others = app.orderedControllers.filter { $0 !== c }
            if let o = others.first, let oi = o.state.entries.compactMap({ e -> String? in if case .pinned = e.kind { return e.id } else { return nil } }).first {
                o.state.openPopover = "widget-" + oi
                c.state.openPopover = "widget-" + (item ?? "none")
                check(o.state.openPopover == nil && c.state.openPopover != nil, "transient: opening a popover on one dock closes the other dock's")
                c.state.openPopover = nil
            }
            check(TransientDismissal.live == baseline, "transient: nothing is left watching afterwards")
        }

        // A popover with a text field takes the keyboard; one without leaves it with the user's app.
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 40))
        let label = NSTextField(labelWithString: "Just text")
        host.addSubview(label)
        win.contentView = host
        check(!PopoverFocus.wantsKeyboard(win), "transient: a popover with only labels does not take the keyboard")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 80, height: 20))
        field.isEditable = true
        host.addSubview(field)
        check(PopoverFocus.wantsKeyboard(win), "transient: a popover with a text field does")
    }
}
