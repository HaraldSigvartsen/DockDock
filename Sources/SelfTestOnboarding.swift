import AppKit

/// Self-test checks for first-run checklist. Called from `SelfTest.run`; add checks here, not in SelfTest.swift, so that
/// features built side by side don't collide there. `check(ok, message)` prints ok/FAIL like every other check.
enum SelfTestOnboarding {
    static func run(_ check: (Bool, String) -> Void) {
    }
}
