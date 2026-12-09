import AppKit

/// Self-test checks for hide when covered. Called from `SelfTest.run`; add checks here, not in SelfTest.swift, so that
/// features built side by side don't collide there. `check(ok, message)` prints ok/FAIL like every other check.
enum SelfTestIntellihide {
    static func run(_ check: (Bool, String) -> Void) {
    }
}
