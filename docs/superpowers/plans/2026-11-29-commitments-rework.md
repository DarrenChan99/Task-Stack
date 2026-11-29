# Commitments rework — phase plan

Spec: `docs/superpowers/specs/2026-11-29-commitments-rework-design.md` (binding). Each task = one spec phase; it builds,
passes `scripts/test.sh`, is committed and installed (`scripts/install.sh`).

### Task 1: Data model, migration cleanup, honest load (spec §1, §4)
- `ItemKind.deadline`; `Item.weight`, `context`, `estimateSource`; migration `v5-commitments` with cleanup.
- LoadCalculator: work vs busy; deadlines 0; recurring 0; multi-day clipped; `CalendarEvent.recurring`.
- Tests: LoadCalculatorTests (deadline 0, recurring 0, multi-day split, done counts), migration cleanup test.

### Task 2: Importance reasoning (spec §2)
- Triage: recurring → event; deadline words before attendee check; model weight; asks for low-confidence weight.
- Capture: Qwen `weight`/`context`; RuleParser weight words; `.deadline` kind.
- Tests: CalendarTriageTests, RuleParserTests, CaptureLLMTests, golden SAT sentence.

### Task 3: Planner (spec §3)
- `Planner.swift`: candidates, score, block minutes, replace leftovers, hints by model; Nightly prep removed.
- Tests: PlannerTests (≤3 blocks, lengths, final-3-days, leftover replaced, skip-today, stop prep, fit free time).

### Task 4: Screens (spec §5 KeyBadge/Today/Week/Month)
- KeyBadge; TodayGrouping keyComing/prep; Week key inline + why; Month ◆ label + ribbon.
- Tests: TodayGroupingTests for key/prep groups.

### Task 5: Brief rewrite (spec §5 Brief)
- CheckInBrief facts/lines/template/prompt; CheckInView steps.
- Tests: CheckInBriefTests.

### Task 6: Stats fixes and stable signing (spec §6)
- AX banner, Dia + title fallback, classify outside Lock in, screen-lock pause, "Cosmo Dev" signing, insight line.
- Tests: StatsQueries best-window test.

### Task 7: Snapshot sync and release/install scripts (spec §7)
- `Snapshot.swift` (write/newer check/restore), app wiring + prompt, release.sh, install-remote.sh.
- Tests: SnapshotTests (write → newer from other Mac → restore).
