# Cosmo (menu bar) V1 Implementation Plan

## Goal

Build Cosmo, a native macOS menu bar app for one user (Ken). You add tasks from anywhere by voice or text, and the app keeps reminding you, with increasing force, until things get done or you visibly decide not to do them. It runs entirely on the Mac: local database, local speech-to-text, local LLM, and no cloud.

## Scope

**Required (V1)**
- Menu bar icon plus a glass panel with four tabs: Today, Week, Month, Stats. A settings button sits in the panel's top corner.
- Capture: press a global hotkey to open a floating pill. It starts listening right away; clicking it or typing switches to text. Esc closes it, Enter submits.
- Three item types: task, habit, reminder. Hover actions, multi-select, and delete with undo.
- A 5-level reminder ladder that gets more intrusive, from a quiet list entry up to a full-window takeover. It uses the system notification banner for level 2 and the app's own windows for levels 3 and 4.
- Snooze tracking. After more than 2 snoozes an item gets a red box and a decision card.
- Lock in mode: one global on/off switch plus automatic schedules. While it's on, distraction is detected and nagged.
- Activity tracking that is always on and feeds Stats, including time per app category.
- A local LLM that turns captures into items, flags tasks needing prep, estimates task length, sorts unknown windows into on-task or off-task, and writes the summary line on Stats.
- Read-only calendar events shown in Today, Week, and Month.
- The pixel-art mascot, upscaled with crisp pixels, in 6 states. There are 12 animals and the tiger is the default.

**Out of scope**
- Claude or any cloud call, sync, other users, and writing to the calendar.
- Managing Claude agents. That belongs to a separate app.
- Per-task timers or Start buttons. Ken uses another app called Latent for focus sessions, so there must be no Start button anywhere.

## Context

- This is a new repo with no existing code.
- The design source of truth is a canvas of mockups: https://claude.ai/artifact/Qj7xgjcjj5WP8Xqoj6c6B7. It is private to Ken, so ask him for a share link or for screenshots.
- The mockups are also in `design/*.html`. They don't render outside the canvas runtime, but the inline CSS gives exact sizes, colors, and copy.
  - `Today.html`: the final Today screen.
  - `WeekMonth.html`, `StatsSettings.html`, `CaptureNudges.html`, `Mascot.html`: the other tabs, capture, nagging, and mascot.
  - The four older Today variants (A to D) on the canvas were rejected. Ignore them.
- Mascot source: `mascots/source/mascot-sheet.png` is a screenshot of 12 animals × 6 states.
- `mascots/native/` holds a first-pass extraction at the true pixel size (about 16×13 each), made by `tools/extract_sprites.py`. Sizes vary by ±1px, and some may have a misplaced pixel. Cleanup is Task 7.
- Ken's other menu bar app (a Claude Code usage meter) sets the visual bar: Liquid Glass, compact, monospace numbers, small pixel mascot.

## Decisions

| Decision | Choice | Reason |
|---|---|---|
| Platform | macOS 26+, SwiftUI with AppKit where needed, Swift 6 | Liquid Glass material; one user, so no need to support older macOS |
| Project setup | XcodeGen `project.yml` generates `Cosmo.xcodeproj` | Can be rebuilt from the command line by an agent |
| Menu bar | Custom `NSStatusItem` plus a borderless `NSPanel` hosting SwiftUI, not `MenuBarExtra` | The panel has to open itself (level 3) and stay open, which `MenuBarExtra` can't do |
| Glass | SwiftUI `.glassEffect()` / `GlassEffectContainer` on a dark crimson aurora background | Matches the mockups. Check the API names against the macOS 26 SDK. |
| Storage | SQLite via GRDB at `~/Library/Application Support/Cosmo/cosmo.sqlite`, versioned migrations | Stats need real queries; SwiftData is too opaque for that |
| Global hotkey | `KeyboardShortcuts` package, default ⌥Space, changeable in Settings | Standard and reliable |
| Speech-to-text | A `Transcriber` protocol. Default is Qwen3-ASR 0.6B, the model Ken already downloaded for the Handy app. Apple's `SpeechAnalyzer` is the fallback. | Ken's choice. How to run Qwen3-ASR in Swift is unresolved; see Risks. |
| LLM | Qwen3 1.7B 4-bit via `mlx-swift-examples` (MLXLLM), about 1 GB, downloaded on first launch | Small and on-device |
| When the LLM runs | Loaded only when needed and unloaded after 60s idle. Called on each capture, on unknown window titles during Lock in (results cached), and in one nightly batch. Never polled continuously. | Ken explicitly does not want a model running all the time |
| LLM output | Each call asks for a fixed JSON format. The app parses it, retries once, then falls back to simple rules: plain text becomes a task with no due date. | Small models break format sometimes |
| Titles | The model shortens titles to 6 words or fewer at capture. The original text goes in `notes`. The UI cuts titles to one line with "…". | Long titles broke the layout |
| Progress on focus tasks | Show time spent on related apps against the estimate ("35m / 90m"), not a % done | Window activity can measure time spent but not how complete a task is. Ken saw a % mockup and this is the stated deviation; confirm with him. |
| Activity source | Front app (`NSWorkspace`), window title (Accessibility API), and browser address via AppleScript (Safari, Chrome, Arc). No screen recording or OCR in V1. | Cheap, and enough to classify activity |
| Notifications | Level 2 uses `UNUserNotificationCenter` with Done and Snooze actions. Levels 3 and 4 are Cosmo's own windows. | macOS can hide or auto-dismiss system notifications, and the top levels must stay visible |
| Color meaning | **Red `#FF5C6C`** only for attention: an item snoozed more than twice, heavy or deadline days, distraction. **Amber `#FFB86B`** for focus work and heavier items. **Green `#7EE2A8`** for light items, progress, and focus time. Neutral `#F6F0F2` text, 66% opacity for secondary text. | Ken: red everywhere looked like everything needed attention |
| Legends and captions | None. No "light / steady / heavy", no "focus vs drift" keys, no small stat captions like "6 switches in 20m". | Ken reads the colors directly; small explanatory text felt AI-generated |
| Fonts | SF Pro for text (Inter in the mockups is a stand-in), SF Mono for numbers | Native look |

## Behavior spec (the details the mockups don't show)

**Reminder ladder.** The icon for each level in the mockup is a moon filling from the bottom: 0, ~30, ~55, ~80% (pink), then full red with a glow.

| Level | Trigger | What happens |
|---|---|---|
| 0 | Not due within 2h | Only in the list |
| 1 | Due within 2h, or a habit's window is open | Dot on the menu bar icon |
| 2 | At the due time, or the model's suggested start time for prep tasks | System banner with mascot image, title, and time. Actions: Done, Snooze. |
| 3 | Level 2 ignored for 15m | Menu bar icon pulses and goes solid red; the panel opens itself and stays until you act |
| 4 | Level 3 ignored for 15m, or a distraction threshold is hit during Lock in | Takeover card centered on the active screen, repeating every 10m. The menu bar icon becomes a live minute counter. |

- The Push strength setting (Gentle to Max, default Max) scales the 15m and 10m timings: Max is ×1, Gentle is ×3.
- Snooze drops the item one level for 30m and adds 1 to `snoozeCount`. Once `snoozeCount > 2`:
  - the item's row gets a red inset outline;
  - the next nag is the decision card: title, a red `↻ n` badge, a "Due …" line, one large **Do it now** button, then three small buttons (Reschedule, Split it up, Drop it). It stays open until one is chosen.
  - "Do it now" only clears the nag and moves the item to the top of Today. It does not start a timer.

**Lock in**
- One toggle in the panel header. Automatic schedules come from Settings (default weekdays 5:30 to 9:30p). Only Ken turns it off.
- While on: activity counts as distraction if the domain or app is on the Distracting list, or if the model judges the window off-task against today's open focus tasks.
- Switching between allowed apps for 20 seconds or less doesn't reset the off-task streak.
- Takeover thresholds: 10m continuous, or 20m total within 30m. Repeat every 10m.
- The takeover card has: the alert mascot, "YouTube · 50m" in large red monospace, "You still have **2h 15m** of work.", a large "Back to [top focus task]" button, and two small ones ("5 more min", "This is work").
- "This is work" stores the app/domain plus title pattern as on-task, so the model isn't asked about it again.
- While off: activity is still logged for Stats, but there are no distraction nags. Task nags still run.

**Capture pill**
- Appears bottom-center on the active screen, 300×60. It never steals focus until clicked or typed into.
- Listening: a glowing pink dot `#FF7A8A` plus a live waveform. There is no ✕ button and no hotkey hints.
- Any keystroke or a click switches to typing with a caret. Under the pill, tags show what the model understood (type, date, estimate).
- On submit: the border glows green (300ms), the pill shrinks from both sides (400ms), and the Undo chip disappears last, after 4s. ⌘Z or Undo reverses the capture. There is no checkmark.

**Today screen** (top to bottom)
1. Header: mascot, date, "**3h 10m** of work left today", Lock in toggle, settings button.
2. Tabs.
3. "N of M done" plus a segmented progress bar, one segment per item, width proportional to its estimate, done segments green.
4. **Focus**: amber cards, larger title, estimate on the right, time-spent bar.
5. **Tasks**: compact rows.
6. **Habits**: rows with a 7-day streak of squares.
7. **Coming up**: this week's rows, plus a prep card for big upcoming deadlines (amber bar for prep hours done out of planned).
8. Bottom pill: "Talk or type".

**Hover and selection**
- Hovering a row or card shows icons for select, snooze, move, and delete.
- Clicking select, or ⌘-clicking a row, enters multi-select. The bottom pill becomes "N selected · Done · Move · Snooze · Delete".
- Delete never asks for confirmation. It shows an undo toast for 5s.

**Week**
- One row per day: label, summary, and a solid rounded bar filled in proportion to planned hours.
  - Green for 1.5h or less, amber up to 3.5h, red above.
- Today's row is highlighted. Heavy days get a red inset outline.
- Expanded days list items with glyphs: ● task, ◆ deadline (amber), ○ event, ◷ reminder.

**Month**
- A calendar grid where every day is a shade of red by planned hours, at alpha .05 / .12 / .22 / .34 / .50. Quiet days stay faint red, never gray.
- Days with a deadline or event get a solid 2px red outline and an amber ◆.
- Clicking a day shows its details underneath.

**Stats**
- Range switch: Day / Week / Month. Three stat cards: Focused, Drifted, Done.
- **"When you focused"**: one rounded bar per day (22pt wide), with 8a at the top and midnight at the bottom.
  - Each bar runs from the day's first logged activity to its last.
  - The fill is a vertical gradient with green stops at the start and end of each focus segment and red stops for drift segments. The gaps between segments blend naturally.
  - Dashed gridlines at 12p, 4p, and 8p. No legend.
  - The algorithm is `FocusGradient` in `design/StatsSettings.html` (the `renderVals` script).
- Longest focus streak: one bar.
- "Where the time went": a bar per category, colored (Code green, YouTube red, School `#8AB4FF`, CAD amber, Chat `#C49BFF`).
- Mascot summary line from the nightly batch.

**Settings**
- Capture: hotkey, listen on open, dictation engine.
- Local model: model choice and status.
- Lock in: schedule, Push strength slider, Distracting chips list.
- Appearance: theme (Crimson aurora default, Graphite, Midnight), mascot picker.

## Data model (GRDB tables)

```text
item(id, kind[task|habit|reminder], title, notes, isFocus, estimateMin, dueAt?, scheduledStart?,
     habitRule?, createdAt, completedAt?, deletedAt?, snoozeCount, nagLevel, nextNagAt?, prepParentId?)
habitCheck(itemId, day)
activitySegment(id, start, end, bundleId, domain?, titleHash, category, verdict[on|off|neutral], lockIn)
classification(key = bundleId|domain|titlePattern, verdict, source[list|model|user], updatedAt)
lockInSchedule(id, weekdays, startMin, endMin)
setting(key, value)
captureLog(id, rawText, parsedJSON, itemId?, at)  -- powers undo and debugging
```

## Files

| File | Responsibility |
|---|---|
| `project.yml` | XcodeGen spec. Targets: `Cosmo` (app), `CosmoCore` (framework, no UI), `CosmoCoreTests` |
| `Cosmo/App/CosmoApp.swift`, `AppDelegate.swift` | Menu-bar-only app (`LSUIElement`), wiring |
| `Cosmo/MenuBar/StatusItemController.swift` | Icon states (outline, dot, solid, red pulse, minute counter); panel show and hide |
| `Cosmo/Panel/PanelWindow.swift`, `PanelRootView.swift` | Glass panel 440×880, tabs, header |
| `Cosmo/Panel/Today/*.swift`, `Week/*.swift`, `Month/*.swift`, `Stats/*.swift`, `Settings/*.swift` | One folder per screen |
| `Cosmo/Capture/CapturePanel.swift`, `CaptureView.swift` | Floating pill, listen→type switch, confirmation animation, undo |
| `Cosmo/Nag/BannerNotifier.swift`, `TakeoverWindow.swift`, `DecisionCardView.swift` | Delivery of levels 2 to 4 |
| `Cosmo/Mascot/Mascot.swift`, `MascotView.swift` | Animal × state lookup; pixel rendering |
| `Cosmo/Theme/Theme.swift` | Color tokens, aurora background, glass styles |
| `CosmoCore/Store/Database.swift`, `Migrations.swift`, `Models.swift` | GRDB setup |
| `CosmoCore/Nag/NagEngine.swift` | Pure function `(items, now, settings) -> [NagAction]` plus the snooze rules |
| `CosmoCore/LockIn/LockInController.swift`, `DriftDetector.swift` | Schedules, streaks, thresholds |
| `CosmoCore/Activity/ActivityMonitor.swift`, `BrowserURLReader.swift` | Logging segments |
| `CosmoCore/LLM/LocalModel.swift`, `Prompts.swift`, `CaptureParser.swift`, `WindowClassifier.swift`, `NightlyBatch.swift` | Model loading and unloading; the JSON calls; rule fallback |
| `CosmoCore/Speech/Transcriber.swift`, `AppleTranscriber.swift`, `QwenASRTranscriber.swift` | Speech-to-text engines |
| `CosmoCore/Stats/LoadCalculator.swift`, `FocusGradient.swift`, `StatsQueries.swift` | Planned hours per day, the gradient stops, totals by category |
| `Cosmo/Resources/Mascots.xcassets` | 72 cleaned sprites plus the menu bar template icon |
| `CosmoCoreTests/*.swift` | See the tests in each task |

## Tasks

Each milestone produces a working app. Build in order.

### Task 1: App shell, theme, panel
- XcodeGen project and a menu-bar-only app.
- The status item opens and closes a 440×880 glass panel anchored under the icon. It closes when clicking outside, unless the app opened it at level 3.
- Header, tab bar, settings button, all four tabs with placeholder content. Aurora background and color tokens from Decisions.
- **Verify:** `xcodegen && xcodebuild -scheme Cosmo build` succeeds. Manually: the icon toggles the panel, and the glass matches `design/Today.html`.

### Task 2: Storage and the Today screen with manual items
- GRDB migrations for the data model. Today laid out exactly as in the behavior spec, with hover actions, multi-select bar, and delete with undo.
- An item with `snoozeCount > 2` gets the red inset outline.
- **Test:** `ModelsTests`: insert, complete, soft-delete, restore. `TodayGroupingTests`: items split correctly into Focus, Tasks, Habits, Coming up. `ProgressTests`: the segmented bar is sized by estimates.
- **Verify:** `xcodebuild -scheme Cosmo test`. Manually: a 120-character title stays on one line with "…".

### Task 3: Capture pill and speech-to-text
- `CapturePanel` behavior from the spec, using `AppleTranscriber` first.
- `QwenASRTranscriber`: start with a spike to find the cheapest way to run Qwen3-ASR 0.6B from Swift (see how the open-source Handy app does it, e.g. its `transcribe-rs` crate, or ONNX/MLX ports). Implement it if it takes under a day; otherwise ship Apple's engine as the default and leave the Qwen option visible but disabled in Settings with a note to Ken.
- At this stage, submitting creates a task with the raw text (rule fallback only).
- **Test:** `CaptureUndoTests`: undo within 10s deletes the item and marks the `captureLog` entry undone.
- **Verify:** Manually: hotkey in any app → speak → text appears → Enter → pill glows, shrinks, Undo chip fades. Esc closes. There is no ✕.

### Task 4: Reminder engine and delivery (levels 0 to 4, snooze, decision card)
- `NagEngine` is a pure function, so it's fully unit-testable. A 30s timer plus wake-from-sleep events call it, and `BannerNotifier` / `StatusItemController` / `TakeoverWindow` / `DecisionCardView` act on its output.
- The takeover and decision card are borderless windows above other windows, shown on the active screen. They can't be dismissed except through their buttons.
- **Test:** `NagEngineTests`:
  - due-time escalation from 0 to 4 with Push strength Max and Gentle;
  - snooze drops one level for 30m;
  - the third snooze produces a decision card;
  - completion clears the nag;
  - habits nag only inside their window.
- **Verify:** test command passes. Manually: set a task due in 1 minute and watch it reach level 4 with the timings shortened in a debug build.

### Task 5: Activity tracking, Lock in, distraction
- `ActivityMonitor` writes `activitySegment` rows on app, title, or address change, and every 15s, merging consecutive identical samples. It asks for Accessibility and Automation permission once, with a short explanation screen.
- `LockInController`: manual toggle plus schedules. `DriftDetector` applies the 20s rule and the takeover thresholds, and feeds level 4.
- "This is work" writes a `classification` row with `source=user`.
- **Test:**
  - `DriftDetectorTests`: quick switches don't reset the streak; 10m continuous triggers; 20m within 30m triggers; nothing triggers when Lock in is off.
  - `ClassificationCacheTests`: a user verdict overrides the model.
- **Verify:** Manually: Lock in on, open youtube.com for 10m (debug: 30s) → the takeover appears with live minutes and the work left.

### Task 6: Local LLM
- `LocalModel` loads Qwen3 1.7B 4-bit through MLX when first needed and unloads after 60s idle.
- Three prompts in `Prompts.swift`, each asking for JSON:
  1. `CaptureParser`: returns `{kind, title (≤6 words), notes, dueAt?, estimateMin, isFocus, needsPrep, prepHours?, habitRule?}`.
  2. `WindowClassifier`: returns `{verdict, category}`, only for window keys not already in `classification`.
  3. `NightlyBatch`: runs at the first wake after 3am. It plans prep sessions (2 to 4 smaller items with scheduled starts) for upcoming deadlines that need prep, re-estimates tasks, and writes the one-line Stats summary.
- If the JSON doesn't parse after one retry, use the rule fallback.
- Settings shows model status and the number of calls today.
- **Test:**
  - `CaptureParserTests` with a stubbed model: valid JSON maps correctly; bad JSON then valid on retry; bad twice → fallback task.
  - `PromptGoldenTests`: 20 sample captures (include "darren should study sat now" → habit, "physics midterm dec 9 8am" → deadline with prep), run against the real model behind `RUN_MODEL_TESTS=1`. At least 18 of 20 must have the right kind and date.
- **Verify:** Activity Monitor shows Cosmo's memory drop back to baseline about 60s after the last call.

### Task 7: Mascot upscale and menu bar icon
- Run `python3 -I tools/extract_sprites.py mascots/source/mascot-sheet.png mascots/native` (already done once).
- Then normalize every sprite onto one fixed canvas (18×15, centered horizontally, bottom-aligned) so the mascot doesn't jump between states.
- Compare each sprite against the sheet at 8× zoom and fix stray or missing pixels by hand. The extraction samples a screenshot, so expect off-by-one pixels on eyes and ears. If Ken has the original sprite files, use those instead.
- **Never use smooth scaling.** Render with `Image(...).interpolation(.none)` at whole-number multiples only: ×3 in headers and banners, ×6 on the takeover card. For banner attachments, pre-render ×8 PNGs with nearest-neighbor scaling. This removes the blurry, low-res look in the mockups.
- The `·`, `~~~ /`, `>_`, `?`, `z`, `!` marks from the sheet are drawn as separate animated SF Mono text beside the sprite, not baked into the image.
- State mapping:

  | State | Shown when |
  |---|---|
  | idle | nothing urgent |
  | talk | banners and the Stats summary |
  | work | Lock in is on |
  | confused | drifting |
  | sleep | Lock in off and nothing due |
  | alert | level 4 and the decision card |

- Menu bar icon: the vector tiger-head outline from `design/Mascot.html` as a template image. States: outline, outline + red dot, solid, solid red + pulse, a "50m" counter pill.
- **Verify:** Manually: on a Retina display every sprite edge is sharp at ×3 and ×6. Switching mascot in Settings updates the header, banners, and takeover.

### Task 8: Week, Month, Stats, Settings
- Build them to the behavior spec, with `LoadCalculator` (planned minutes per day = estimates of items due or scheduled that day, plus prep sessions) and `FocusGradient`.
- **Test:**
  - `LoadCalculatorTests`: bands at 1.5h and 3.5h; a deadline day counts as critical.
  - `FocusGradientTests`: segments [(9,11,F),(11.5,12,D)] give green stops at 0% and 66.7% and red stops at 83.3% and 100%; an empty day gives a zero-height bar.
  - `StatsQueriesTests`: totals by category from fixture segments.
- **Verify:** the test command passes. Manually: compare each tab side by side with `design/WeekMonth.html` and `design/StatsSettings.html`.

## Acceptance checklist (Ken's own words, condensed)
- [ ] There is no Start button or per-task timer anywhere.
- [ ] Red appears only on things that need attention.
- [ ] No legends or small explanatory captions.
- [ ] Ignored items show the red outline, not a "snoozed 3×" label.
- [ ] Focus tasks look clearly weightier than quick tasks.
- [ ] Every progress bar is solid and rounded, with no dotted or ASCII fills.
- [ ] The capture pill has no ✕. Esc closes it. Confirmation is a glow and shrink, with no checkmark.
- [ ] The decision card has one large primary button and three small ones.
- [ ] The mascot is sharp at every size.
- [ ] The model is idle (unloaded) whenever there's nothing to process.

## Risks and open decisions
- **Running Qwen3-ASR from Swift** is unproven. That's why Task 3 starts with a spike, with Apple's engine as the fallback.
- **The `.glassEffect` API and other macOS 26 SwiftUI names** were written from memory. Check them against the installed SDK before building on them.
- **Browser addresses need AppleScript (Automation) access per browser.** Firefox doesn't support this, so for Firefox only the window title is available.
- **⌘Z for undo** only works while the capture chip has keyboard focus. Make the chip a key panel for its 4s lifetime.
- **The "35m / 90m" progress display** was chosen over a percentage. Confirm with Ken.
- **The LLM's time estimates drive the load colors.** If they're consistently off, add one-click estimate correction on hover (a V1.1 candidate, not in V1).
