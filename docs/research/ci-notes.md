# CI notes

`.github/workflows/ci.yml` runs on every push to `main` and every pull request, on `macos-latest`. It builds with `./build.sh`
(arm64, ad hoc signature on a runner), checks the binary is arm64 and the bundle verifies (`codesign --verify --deep --strict`,
`plutil -lint`), then runs `Tools/selftest.sh` with `CI=true`. It has read-only permissions, uploads nothing, and uses no secrets.

## What the self-test skips on CI (and why)

`CI=true` (or `--selftest-ci`) makes the app print this list at the top of the log and skip, not delete:

- the idle-budget checks (`SelfTestPerf`): frames, CPU and wakeups of idle docks. A runner has no real display link and a noisy VM CPU.
- the gallery idle check (`SelfTestGallery.idle`), same reason.
- checks that need the docks to draw (`checkLive`): they still run, but a failure is reported as `skip` (as on a locked screen) instead of `FAIL`,
  because a runner may have no usable display. If they pass there, they count.

Everything else (config, layout maths, menus, widgets' logic, updater rules, settings catalog, source-scan tests) runs and fails the job.
On a developer Mac `Tools/selftest.sh` runs both passes (logic, then timing under the machine-wide lock).

## README badge proposal (the release agent decides)

```markdown
[![CI](https://github.com/HaraldSigvartsen/DockDock/actions/workflows/ci.yml/badge.svg)](https://github.com/HaraldSigvartsen/DockDock/actions/workflows/ci.yml)
```

Put it on the line under the title, next to any release/licence badges.

## Not verified

The workflow has not run on GitHub yet (nothing was pushed to a PR from here). The first run may show that the runner's macOS or Xcode
is older than the code needs (macOS 14 SDK APIs are used) or that some `checkLive` check behaves differently; fix by reading the log, the skip list is the lever, never a loosened check.
