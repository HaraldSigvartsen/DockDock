import AppKit
import ApplicationServices

/// Self-test checks for window previews. Called from `SelfTest.run`; add checks here, not in SelfTest.swift, so that
/// features built side by side don't collide there. `check(ok, message)` prints ok/FAIL like every other check.
enum SelfTestPreviews {
    static func run(_ check: (Bool, String) -> Void) {
        func rec(_ title: String, min: Bool = false, wid: CGWindowID = 0, sub: String? = kAXStandardWindowSubrole as String,
                 size: CGSize = CGSize(width: 800, height: 600)) -> WPWindowRecord {
            WPWindowRecord(subrole: sub, size: size, minimized: min, title: title, windowID: wid)
        }
        let list = WPWindowList.build(pid: 42, records: [
            rec("A", min: true, wid: 11),
            rec("B", wid: 12),
            rec("palette", sub: kAXFloatingWindowSubrole as String),
            rec("tiny", size: CGSize(width: 20, height: 20)),
            rec("C"),
            rec("D", min: true),
            rec("Dialog", sub: kAXDialogSubrole as String),
        ])
        check(list.map(\.title) == ["B", "C", "Dialog", "A", "D"],
              "preview list keeps real windows only, open ones first and minimised ones last, in the app's own order")
        check(list.map(\.id) == ["w12", "p42-4", "p42-6", "w11", "p42-5"],
              "preview windows get stable ids from the window number, or from the position when there is none")

        let gone = WPWindowList.removing("w12", from: list)
        check(gone.map(\.title) == ["C", "Dialog", "A", "D"]
              && WPWindowList.removing("x", from: gone).count == 4
              && WPWindowList.removing("w11", from: WPWindowList.build(pid: 1, records: [rec("A", wid: 11)])).isEmpty,
              "closing a window removes it in place; closing the last one leaves an empty list (the preview closes)")

        let mini = WPWindowList.minimising("w12", in: list)
        check(mini.map(\.title) == ["C", "Dialog", "B", "A", "D"] && mini.first { $0.id == "w12" }?.minimized == true
              && mini.count == list.count && WPWindowList.minimising("w11", in: list).map(\.id) == list.map(\.id),
              "minimising a window moves it to the minimised group and keeps it listed; minimising a minimised one changes nothing")

        let on = WPWindowList.buttons(trusted: true, hovered: true, minimised: false)
        let onMin = WPWindowList.buttons(trusted: true, hovered: true, minimised: true)
        let noAX = WPWindowList.buttons(trusted: false, hovered: true, minimised: false)
        let idle = WPWindowList.buttons(trusted: true, hovered: false, minimised: false)
        check(on == (true, true) && onMin == (true, false) && noAX == (false, false) && idle == (false, false),
              "close and minimise show on a hovered thumbnail only with Accessibility; a minimised window gets no minimise button")
        check(WPWindowList.middleClickTarget(trusted: true, hoveredID: "w12") == "w12"
              && WPWindowList.middleClickTarget(trusted: false, hoveredID: "w12") == nil
              && WPWindowList.middleClickTarget(trusted: true, hoveredID: nil) == nil,
              "middle-click closes the hovered thumbnail, and does nothing without Accessibility or a hovered window")
    }
}
