# Cosmo rework: Key commitments, honest load, useful brief, Mac swap

## Context
In real use, Cosmo fails at its core job. Evidence from the live database (`~/Library/Application Support/Cosmo/cosmo.sqlite`):
- **Prep spam.** 42 of the 60 items were made by the nightly prep agent (`Sources/CosmoCore/LLM/Nightly.swift`). Each deadline gets up to 4 generic 30-minute steps. Titles never name what they're for ("Review 10 practice problems" appears 4 times on one day). Deleted batches come back.
- **Big things look like filler.** Calendar triage imports "Driving Test", "APUSH Quiz" and the Finals as plain `.task` rows with invented estimates (60/95/120 min). They are styled the same as any task. `Item` has no importance field, only `isFocus`.
- **Every day is heavy.** Attended deadlines count their estimate as work on the due day. Timed routine events like "School" count their full length as meeting load. Multi-day timed events dump all their minutes on the first day. Month ends up shaded almost everywhere.
- **SAT is missing.** It is not on the calendar and the app has no way to learn about it.
- **Brief says nothing.** `CheckInBrief` lists the top 3 tasks plus generic lines. It never says "driving test in 2 days, review today".
- **Stats is blind.** 726 of 767 segments have no title (Accessibility grant lost on every ad-hoc rebuild). Dia isn't a supported browser (441 min in "Other"). Unknown apps are only classified during Lock in. Locked-screen time is logged as activity.
- **No easy way to move to a second Mac.**

What the user wants:
- The AI reasons about importance. One-off events matter more than recurring ones, and it asks only when truly unsure.
- Tell it big things in plain words ("SAT Dec 5, huge, weak at math").
- Instead of many steps, **one daily prep block per Key commitment, with 2–3 hints**.
- Key events stand out on every screen.
- Swapping Macs is easy, with occasional short back-and-forth.

## Design

### 1. Data model (migration `v5-commitments`)
- `ItemKind.deadline`: a dated thing you attend or hand in. It **adds no work load**; its prep blocks do.
- New `Item` columns: `weight: Int` (0 none, 1 normal, 2 big, 3 huge; Key = weight ≥ 2), `context: String?`, `estimateSource` (user | ai | default).
- A prep block is an `Item` (kind task) with `prepParentId`; hints in `notes`, one per line.
- Migration cleanup: soft-delete open prep children (`prepParentId` set); convert imported calendar items with a "deadline" verdict to `.deadline`.

### 2. Importance reasoning
- **Calendar**: pass `recurring` (`EKEvent.hasRecurrenceRules`) and title occurrence count in the fetch window. Recurring = routine: verdict event, weight 0. Deadline rule adds test, quiz, midterm, final, exam, LEQ, application, deadline and runs before the attendee/URL check. Model batch also returns `weight`; confidence < 0.7 becomes an ask in the check-in ("Is *Driving Test* a big deal?" Light / Normal / Big / Huge).
- **Capture**: Qwen schema gains `weight` and `context` ("SAT Dec 5, this is huge, I'm weak at math" → `.deadline`, weight 3, that context). RuleParser maps huge/big/important to a weight.
- **Weekly ask**: Mondays the check-in asks "Anything big coming I should know about?" with a capture field.

### 3. Planner (replaces Nightly prep)
Each morning it plans **today only**.
- Candidates: deadlines with weight ≥ 1 within horizon (huge 30 d, big 14, normal 4). Score = weight ÷ days left; top 3 get a block (**max 3 prep blocks/day**).
- Block length (code, not model): huge 90 / 120 final 3 days; big 45 / 60; normal 30 / 30. Scaled down to fit today's free time. Per-commitment override ("SAT: 2h/day").
- Title: "SAT prep · 6 days".
- Model writes only 2–3 hints from title, context, days left, earlier blocks' hints.
- Yesterday's unfinished block is replaced, not stacked. Deleting a block = skip today. "Stop prep" on the commitment ends it.
- Re-estimate stays, only for items whose estimate source is default.

### 4. Honest load
- **Work** = task estimates + prep blocks. Deadlines add 0. Done items still count toward their day.
- **Busy** = timed non-recurring events, clipped per day. Reduces free time, not work.
- Recurring routine events add nothing. Bands and Month shading use work only.
- Week and Month list multi-day events on every day they cover.

### 5. Screens
- **KeyBadge** (`Panel/KeyBadge.swift`): ◆ coloured by weight, title, countdown ("in 2 days", "TODAY"); huge gets a filled accent background. Used everywhere a deadline shows.
- **Today**: Coming up strip (Key deadlines, next 14 days) → Prep blocks (parent countdown, hints, Start / Lock in) → Focus → Tasks → Habits. Generic coming-up folds into a collapsed list.
- **Week**: each day row shows its Key event inline; heavy days name why.
- **Month**: shading by work; Key deadlines ◆ + short label; huge ones show a countdown ribbon on days leading up.
- **Brief**: facts = Key commitments by urgency (name, days left, today's block + minutes), overdue, today's work vs free time, asks. Model phrases a short ordered plan; template says the same. Steps: Today's plan → Is this a big deal? → Anything big coming? (Mondays) → Lock in.

### 6. Stats that actually sees you
- Accessibility banner (Stats + Settings) when `AXIsProcessTrusted()` is false, button re-opens the pane.
- Dia (`company.thebrowser.dia`) in the browser list; window-title fallback for unsupported browsers.
- Classify unknown apps outside Lock in too (background batches via `AsyncGate`, behind capture).
- Pause on screen lock (`com.apple.screenIsLocked`), drop `loginwindow`.
- Stable self-signed identity "Cosmo Dev" instead of ad-hoc.
- Insight line: top 2-hour focused window over 14 days → "You focus best 7–9pm; lock in then?" One tap creates a Lock in schedule.

### 7. Swapping Macs
- Snapshot to sync folder (default `~/Library/Mobile Documents/com~apple~CloudDocs/Cosmo/`) on quit, sleep, hourly: GRDB `backup(to:)` + `meta.json` (Mac name, timestamp).
- On launch/wake, newer snapshot from a different Mac → "Load newer data from *MacBook Air* (2h ago)?" Yes backs up local DB and replaces it. Last writer wins.
- `scripts/release.sh` (build, zip, `gh release create`), `scripts/install-remote.sh` (curl one-liner: download, clear quarantine, move to /Applications). Model weights re-download from Settings.

### Explicitly skipped
Live two-way merge sync; projects/tags; multi-step prep plans; an editable "Big things" screen.

## Verification
- `scripts/test.sh` with new tests: LoadCalculator (deadlines/recurring add 0, multi-day clipped); Planner (≤ 3 blocks, lengths by weight, leftover replaced); Triage (recurring routine, Driving Test deadline, low confidence → ask); capture golden (SAT → weight 3 + context).
- Planner golden on Qwen; manual check on a copy of the live DB; Stats titles/Dia; swap with two `-db` paths and a temp sync folder.
