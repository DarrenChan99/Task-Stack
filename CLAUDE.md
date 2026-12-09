# Cosmo: agent notes

Cosmo is a macOS 26+ menu bar task app for Apple Silicon. It's a Swift package with no Xcode project. User-facing install and first-run steps live in `README.md`. The product spec is `docs/V1-PLAN.md`, and the mockups are `docs/design/*.html`.

## Setting up a new Mac (do this first)

1. **Toolchain.** Install the Xcode 26 Command Line Tools **and** `/Applications/Xcode.app`:
   - `swift` builds with the CLT, so leave `xcode-select -p` at `/Library/Developer/CommandLineTools`. `scripts/test.sh` hardcodes CLT framework paths and breaks on an Xcode-only setup.
   - `scripts/build-metallib.sh` borrows Xcode.app's `metal` compiler, which the CLT lack. `METAL_DEVELOPER_DIR` points it somewhere else.
2. **Build and test.** Run `scripts/test.sh`, then `scripts/install.sh`. The first build resolves packages and compiles the MLX Metal kernels, so it takes several minutes. The first build also creates a self-signed "Cosmo Dev" identity in `~/Library/Keychains/cosmo-dev.keychain-db` (`scripts/signing-identity.sh`), and it's expected to.
3. **Bring the data over.** Follow "Moving to a new Mac" in `README.md`. In short: iCloud Drive on, install, accept the "Load newer data" prompt, re-grant permissions, re-download the model.
   - Not synced, so set by hand: accent, mascot and the capture shortcut (Settings). The old Mac used midnight, penguin and ⌥Space.
   - If the user moved with **Migration Assistant**, run `defaults delete app.cosmo.Cosmo syncMacId` before launching. Two Macs sharing an ID overwrite each other's snapshot without asking.

## Commands

| | |
|---|---|
| `scripts/test.sh [--filter X]` | CosmoCore unit tests (Swift Testing). Run before every commit. |
| `scripts/build-app.sh [debug\|release]` | builds `build/Cosmo.app` and prints its path |
| `scripts/install.sh` | release build → `/Applications/Cosmo.app`, then relaunches it |
| `TAG=vX.Y.Z scripts/release.sh [notes]` | publishes a GitHub release (needs `gh auth login`). This is outward-facing, so ask first. |
| `swift run qwen-spike "<text>"` | runs the local model against one capture (`tools/qwen-spike`) |

The curl installer (`scripts/install-remote.sh`) pulls the **latest release**, not the branch. A pushed change doesn't reach curl installs until a release is cut.

Debug launch flags are listed at the top of `Sources/Cosmo/App/Debug.swift`. Use `-db PATH` for a scratch database so the real data and the iCloud snapshot stay untouched. To check UI without screen access, use the `-snapshot*` / `-iconSheet` flags (they render a PNG and quit) and `-demoNudge` for nudge cards.

## Layout

- `Sources/CosmoCore`: logic, all testable. Store (GRDB + migrations + Snapshot sync), Capture (rule parser + LLM), Nag (reminder ladder), Calendar, Stats, Today, CheckIn, LLM (MLX Qwen 3.5 4B + Apple Foundation Models fallback).
- `Sources/Cosmo`: the AppKit/SwiftUI app (main-actor by default). Panel tabs, MenuBar gauge, Capture pill, Nag windows, Mascot, Theme.
- `Tests/CosmoCoreTests`: only CosmoCore is unit-tested. Keep logic there so it stays testable.
- `assets/`, `tools/*.py`: mascot sprite and app-icon sources. `make_icon.py` builds `AppIcon.icns`.

## Data

- Live DB: `~/Library/Application Support/Cosmo/cosmo.sqlite`. Models: `…/Cosmo/models` (about 3 GB, downloaded from Settings › Agents).
- Sync is `Snapshot.swift` + `SyncController.swift`. A copy goes to `iCloud Drive/Cosmo/` on quit, sleep and hourly, and only when something changed. At launch and on wake, a newer copy from another Mac is offered. Last writer wins, and local data is kept aside in `cosmo.before-sync.sqlite`.
- Schema changes go through `Store.migrator`. Add a migration and never edit a shipped one: a snapshot from an older Cosmo is migrated on load.

## Conventions

- Branch `mvp` is the only branch and the GitHub default. There is no `main`. Commit and push to `mvp` when the user asks.
- Minimal code. Mark deliberate shortcuts with a `// ponytail:` comment that names the limit.
- Commit messages: one plain-English line describing what the user sees change.
- The repo is public. Keep personal details (emails, Mac names, IDs) out of it.

## Known gotchas

- `@Entry` (SwiftUI macro) isn't available in the test build. Write a manual `EnvironmentKey` instead.
- `Color.clear` fills aren't hit-testable. Use `.contentShape(...)` for tap targets.
- `CPLUS_INCLUDE_PATH` in the scripts works around stale CLT C++ headers. It's harmless on a clean Mac.

## Design preferences

- The menu bar icon must not be a planet or orbit, because the user already has one from another app. They also disliked a dashed "drifting" ring.
