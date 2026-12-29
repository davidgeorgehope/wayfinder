# CI

Wayfinder's **Build and test** job compiles the checked-in Xcode project, runs the unit and UI tests, and checks Release entitlements.

## Default runner: Mac mini

Pull requests and pushes to `main` run on David's Mac mini, a self-hosted macOS arm64 runner labelled:

```text
self-hosted, macOS, ARM64, wayfinder-mini
```

The mini is started on demand and takes one job at a time. A bot starts the runner with `wayfinder-ci-mini`, a box-side script that lives outside this repository. Until that runner is online, the job stays queued. That wait is expected.

Xcode on the mini is `/Volumes/Work/Xcode.app`. The workflow sets `DEVELOPER_DIR` to `/Volumes/Work/Xcode.app/Contents/Developer` and does not call `sudo xcode-select`. DerivedData, result bundles, Swift package checkouts, the package cache, and module caches all live under `/Volumes/Work/wayfinder-ci/` so CI writes stay off the internal disk. Each run deletes leftover `.xcresult` bundles in that Results directory before testing.

The mini already has the tools CI needs. The workflow does not install anything with Homebrew or `sudo`. If a step needs XcodeGen, it is `/opt/homebrew/bin/xcodegen`.

The mini's display resolution must never be changed. Self-hosted runs skip `scripts/ci-screen.swift` and every other step that would change screen resolution or display settings.

## Hosted runner

GitHub-hosted `macos-15` remains available when a run is started by hand. In **Actions → CI → Run workflow**, set **runner** to `hosted`. The default for a manual run is still `mini`.

On `macos-15` the job behaves as it did before the mini: it selects Xcode with `sudo xcode-select`, may enlarge a small hosted display so the UI-test window fits, and writes DerivedData in the workspace.

## Failures

The job fails if `xcodebuild test` exits non-zero. On failure it uploads the `.xcresult` bundle as an artifact with 5-day retention.

The job timeout is 60 minutes. A newer run on the same ref cancels the one in progress (`concurrency: ci-${{ github.ref }}`).
