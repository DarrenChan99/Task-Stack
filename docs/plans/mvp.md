# Cosmo MVP Plan: the core loop

## Context
`~/Downloads/cosmo-handoff/PLAN.md` describes the full V1 of Cosmo, a native macOS menu bar app that nags Ken until each task is done or visibly dropped. It has 8 tasks, a local LLM, Qwen ASR, activity tracking, Lock in, four tabs, and 72 sprites. Building all of it before Ken can use anything is slow, and two parts are risky: the MLX LLM and Qwen ASR from Swift.

The MVP is the smallest slice that delivers the product's core promise: **capture a task from anywhere, and get nagged with increasing force until you act on it.** Everything else waits until after the MVP. The scope was confirmed with the user: core loop only.

The repo `/Users/darren/Task-Stack` is empty (no commits). The handoff folder stays outside the repo. Its assets and design files are copied in where they're needed.

## In the MVP
- Menu bar icon plus a glass panel (custom `NSStatusItem` + `NSPanel`, per the handoff Decisions). Tabs show **Today** only. Week, Month, and Stats appear as disabled tabs or are hidden.
- Today screen: header (mascot, date, "Xh Ym of work left"), "N of M done" with a segmented bar, then Focus, Tasks, Habits, and Coming up (no prep cards), plus a bottom "Talk or type" pill.
- Hover actions (select, snooze, delete), ⌘-click multi-select, and delete with a 5s undo toast. Rows with `snoozeCount > 2` get a red inset outline.
- Capture pill on the global hotkey ⌥Space via `KeyboardShortcuts`. It listens with **Apple `SpeechAnalyzer` only**, switches to typing on any key, and confirms with the glow and shrink. The Undo chip has ⌘Z.
- A **rule-based capture parser** in place of the LLM (details below).
- The full **nag ladder, levels 0 to 4**: banner with Done and Snooze actions, the panel opening itself, a takeover card, the snooze rules, the decision card, and Push strength.
- **Tiger mascot only**, in 4 used states (idle, talk, sleep, alert), with pixel-perfect scaling, plus the menu bar template icon and its states.
- Settings sheet: hotkey, Push strength, and launch at login.

## Deferred until after the MVP, in suggested order
1. Local LLM (Qwen3 1.7B MLX): title shortening, estimates, prep detection, nightly batch.
2. Week and Month tabs, plus read-only calendar events (EventKit).
3. Activity tracking, Lock in, distraction takeovers, the Stats tab.
4. Qwen3-ASR engine (Handy's GGUF is at `~/.cache/huggingface/hub/models--handy-computer--Qwen3-ASR-0.6B-gguf`).
5. The other 11 mascots, themes, and the mascot picker.

The data model keeps the V1 columns (`isFocus`, `estimateMin`, `prepParentId`, and so on), so none of these needs a migration rewrite.

## Toolchain note
Full Xcode is at `/Applications/Xcode.app`, but `xcode-select` points to the CommandLineTools. Either run `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer` once (Ken has to do this), or prefix builds with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. The host runs macOS 27.2 and Swift 6.3, and XcodeGen is installed. Set the deployment target to macOS 26. Check the `.glassEffect` / `GlassEffectContainer` names against the installed SDK before using them.

## Structure (a subset of the handoff "Files" table)
- `project.yml` with targets `Cosmo` (app, `LSUIElement`), `CosmoCore` (framework), and `CosmoCoreTests`. SPM deps: GRDB and KeyboardShortcuts.
- `Cosmo/App/`: `CosmoApp.swift`, `AppDelegate.swift`
- `Cosmo/MenuBar/StatusItemController.swift`: icon states and panel toggle
- `Cosmo/Panel/`: `PanelWindow.swift`, `PanelRootView.swift`, `Today/*.swift`, `Settings/SettingsView.swift`
- `Cosmo/Capture/`: `CapturePanel.swift`, `CaptureView.swift`
- `Cosmo/Nag/`: `BannerNotifier.swift`, `TakeoverWindow.swift`, `DecisionCardView.swift`, `NagScheduler.swift` (30s timer plus wake events → engine → delivery)
- `Cosmo/Mascot/`: `Mascot.swift`, `MascotView.swift` (`.interpolation(.none)`, integer scales ×3 and ×6)
- `Cosmo/Theme/Theme.swift`: tokens from the handoff Decisions table (red `#FF5C6C`, amber `#FFB86B`, green `#7EE2A8`, text `#F6F0F2`) and the aurora gradients from `design/Today.html` (`.aur` CSS)
- `CosmoCore/Store/`: `Database.swift`, `Migrations.swift`, `Models.swift` (all V1 tables except `activitySegment`, `classification`, `lockInSchedule`; add those later)
- `CosmoCore/Nag/NagEngine.swift`: pure `(items, now, settings) -> [NagAction]`
- `CosmoCore/Capture/RuleParser.swift`, `CaptureService.swift` (insert + `captureLog` + undo)
- `CosmoCore/Speech/Transcriber.swift` (protocol), `AppleTranscriber.swift`
- `CosmoCore/Today/TodayGrouping.swift`, `ProgressSegments.swift`
- `Cosmo/Resources/Mascots.xcassets`: 4 tiger sprites, ×8 banner PNGs, menu bar icon

## Rule-based capture parser (stands in for the LLM)
- Dates and times come from `NSDataDetector(.date)` plus small regexes for "tonight", "tmrw", and weekday names.
- Kind: phrases like "every day", "daily", "each morning", or "every <weekday>" → **habit** (with a `habitRule`). A leading "remind me" or "reminder" → **reminder**. Everything else → **task**.
- Estimate: an explicit "30m", "1h", or "2 hrs" is used if present. Otherwise default to 15m for tasks and 0 for reminders.
- Focus: a leading `!`, the word "focus", or an estimate ≥ 60m sets `isFocus`.
- Title: the text with the parsed date phrase and flags removed, capped at 6 words with an ellipsis. The raw text goes in `notes`.
- Tags under the pill show the parsed kind, date, and estimate live as you type.

## Milestones (each one leaves a working app)
1. **Shell.** XcodeGen project, status item, a 440×880 glass panel that closes on outside click, header and tabs, aurora background.
   *Verify:* `xcodegen && xcodebuild -scheme Cosmo build`; the icon toggles the panel.
2. **Store + Today.** GRDB migrations and the Today layout with hover, multi-select, undo delete, and the red outline at `snoozeCount > 2`. Seed with a debug "add sample items" menu.
   *Tests:* `ModelsTests`, `TodayGroupingTests`, `ProgressTests` (from handoff Task 2). Manually, a 120-character title truncates to one line.
3. **Capture.** Pill panel (non-activating until clicked or typed into), Apple transcriber, `RuleParser`, confirmation animation, ⌘Z undo (chip as a key panel for 4s).
   *Tests:* `RuleParserTests` (about 20 phrases, including "physics midterm dec 9 8am" → task due Dec 9 08:00 and "study sat every day 7pm" → habit), `CaptureUndoTests`.
4. **Nag ladder.** `NagEngine` plus delivery: level 1 icon dot, level 2 `UNUserNotificationCenter` banner with Done/Snooze, level 3 panel self-opens and pins, level 4 takeover on the active screen every 10m with the icon's minute counter. Snooze −1 level for 30m; snooze #3 → decision card (Do it now / Reschedule / Split it up / Drop it). Push strength scales timings ×1 to ×3. Add a debug flag that compresses minutes to seconds.
   *Tests:* `NagEngineTests` (the 5 cases from handoff Task 4).
5. **Mascot + icon + Settings.** Normalize the 6 tiger sprites onto 18×15 (bottom-aligned) and hand-fix pixels against `mascots/source/mascot-sheet.png` at 8×. The status marks (`z`, `!`, `?`) are SF Mono text overlays. Menu bar tiger-head template icon from `design/Mascot.html`. Settings sheet.
   *Verify:* sprites are sharp at ×3/×6 on Retina; every icon state is reachable via the debug flag.

## Reuse from the handoff
- Copy `PLAN.md` to `docs/V1-PLAN.md`, `design/*.html` to `docs/design/`, `mascots/` to `assets/mascots/`, and `tools/extract_sprites.py` to `tools/`. Run it with `python3 -I`.
- Take the exact sizes, colors, and copy from the inline CSS in `docs/design/Today.html` and `CaptureNudges.html` (pill, banner, takeover, decision card).
- Take the behavior from the handoff's "Behavior spec" sections for the ladder, snooze, the capture pill, and hover/selection. Copy them as written.

## MVP acceptance (subset of Ken's checklist)
- [ ] No Start button or timer anywhere.
- [ ] Red only on attention states (snoozed >2, nag level 3+, decision card).
- [ ] No legends or explanatory captions.
- [ ] Ignored items show the red outline, not a "snoozed 3×" label.
- [ ] Focus cards look clearly weightier than task rows.
- [ ] Progress bars are solid and rounded.
- [ ] The capture pill has no ✕, Esc closes it, and confirmation is a glow + shrink.
- [ ] The decision card has 1 large button + 3 small ones.
- [ ] The tiger is sharp at every size.

## End-to-end verification
1. `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -scheme Cosmo test` passes all CosmoCore tests.
2. Launch the debug build with compressed timings: ⌥Space in another app → say "call dentist in 2 minutes" → Enter → the item appears in Today with its due time → watch the dot (L1), the banner (L2), the panel self-opening (L3), and the takeover (L4).
3. Snooze it three times → the red outline appears in Today and the next nag is the decision card. "Drop it" removes the item with an undo toast.
4. Quit and relaunch: the items and their nag state persist from `~/Library/Application Support/Cosmo/cosmo.sqlite`.

## Open items to confirm with Ken
- Hide the Lock in toggle in the MVP header (recommended) or show it disabled?
- "35m / 90m" spent-time display: without activity tracking, MVP focus cards show the estimate only.
