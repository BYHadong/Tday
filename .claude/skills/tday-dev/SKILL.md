---
name: tday-dev
description: Mandatory development workflow for the Tday Flutter app (Android + Windows/macOS/Linux desktop + web, privacy-first local-AI lifelog). Use it for EVERY task that writes or changes code in this repository - new features, screens, bug fixes, refactors, UI tweaks. It enforces the clean-code rules, the error checks (format, analyze, test, runtime), and the two-round visual QA loop that runs the app, saves screenshots to docs/screenshots/, reviews them, fixes what looks wrong, and keeps only the final screenshots.
---

# Tday development workflow

Follow every phase below, in order, for every code change. Do not skip a phase
because the change "looks small". If a phase cannot run (missing device, tool
failure), say so explicitly in the final report - never claim it passed.

Supporting references (read them when the phase points to them):

- `references/clean-code.md` - coding rules for this repo (read before writing code)
- `references/error-checks.md` - exact commands and pass criteria for the error gate
- `references/screenshot-qa.md` - how to run the app, capture, name, review and clean up screenshots
- `../tday-state-navigation/SKILL.md` - Riverpod state and go_router navigation rules (read it for any change that touches data in widgets, screens, routes or navigation)

## Project facts (source of truth: the repo itself)

- Branch for development: `dev`. Do not commit to `master`. `design/` (Figma exports) lives only on the `figma-design` branch and is git-ignored on `dev`.
- Toolchain: Flutter 3.50.x stable, Dart SDK `^3.14.3` (see `pubspec.yaml`). Lints: `flutter_lints` via `analysis_options.yaml`.
- State management: `flutter_riverpod` 3 (`tdayStoreProvider`, `Notifier`s). Navigation: `go_router` 18 (`tdayRouterProvider`, paths in `TdayRoute`). Both are decided; follow the `tday-state-navigation` skill and do not introduce alternatives.
- Material widgets come from `package:material_ui` (the decoupled Material package). Use the same import style the existing files use; do not mix in `package:flutter/material.dart`.
- Design tokens live in `lib/theme/` (`TdayTheme`, `TdayColors`, `TdayColorSchemes`, `TdaySpace`, `TdayRadius`, `TdayTypography`). UI code uses these, never raw values.
- Product spec: `docs/PROJECT_PLAN.md` (features F-01..F-05, architecture, data model). Screen spec: `docs/SCREEN_SPEC.md` (screen IDs `SCR-xxx`, breakpoints, tokens). Read the sections relevant to the task before planning.
- Breakpoints: mobile `< 600`, tablet `600-1023`, desktop `>= 1024` logical px. Artboards: 390x844, 834x1194, 1440x900.
- Privacy-first: the app never sends user data to external servers. Only LAN sync with the user's own PC and the local LLM (`localhost`) are allowed. Optional BYOK cloud calls happen only behind an explicit user setting.

## Phase 0 - Understand and plan

1. Read the task, then the matching parts of `docs/PROJECT_PLAN.md` and `docs/SCREEN_SPEC.md` (feature ID, screen ID, data model entities).
2. Read the existing code you will touch and its neighbours. Reuse what exists before adding anything new.
3. Run `git status` and note any uncommitted changes that are not yours. Never overwrite, revert, reformat or commit them unless the user asks.
4. Write a short plan: files to add/change, the screens affected (by `SCR-xxx` and route), and the tests you will add. If the task needs a new package or an architectural choice that is not yet made in the repo (for example the database; state management and routing are already decided - see the `tday-state-navigation` skill), state the choice and the reason in the plan; ask the user first when the choice is hard to reverse.

## Phase 1 - First development round

1. Read `references/clean-code.md` and implement the plan following it.
2. Add or update tests for every piece of logic and every new widget/screen you add.
3. Run the error gate in `references/error-checks.md`. Fix every finding and re-run until the gate is fully green. Do not move on with a red gate.

## Phase 2 - Run the app and capture round-1 screenshots

1. Follow `references/screenshot-qa.md` to launch the app and capture every affected screen at the required viewports and themes.
2. Save them to `docs/screenshots/` with the `__v1.png` suffix, using the naming rule in that file.
3. While the app runs, watch the console/log for runtime errors (exceptions, `RenderFlex overflowed`, assertion failures). Any runtime error is a defect for Phase 3.

## Phase 3 - Review the screenshots

1. Open and actually look at every screenshot you captured (view the image file; do not judge from file size or from the code).
2. Check each one against the review checklist in `references/screenshot-qa.md` and against the spec for that screen in `docs/SCREEN_SPEC.md`.
3. Write down every problem as `screen / viewport / theme - problem - planned fix`.
4. If there are no problems, the round-1 screenshots are final: go to Phase 5.

## Phase 4 - Second development round (only if Phase 3 found problems)

1. Fix every problem from Phase 3. Keep the fixes within the task's scope.
2. Run the full error gate again until green.
3. Re-capture **only** the screens you changed in this round, with the `__v2.png` suffix (same name otherwise).
4. Delete the `__v1.png` file of every screenshot that now has a `__v2.png`. Keep the `__v1.png` of screens you did not change in round 2 - they are already final.
5. Review the new screenshots exactly as in Phase 3. If problems remain, repeat this phase with `__v3`, deleting the superseded version each time. Stop after round 3 and report whatever is still open instead of looping further.

Invariant at the end: for each `screen x viewport x theme` there is exactly one screenshot in `docs/screenshots/` for this task - the latest version.

## Phase 5 - Finish

1. Stop every process you started (`flutter run`, web server, emulator you launched, headless browser).
2. Confirm the error gate is green on the final code.
3. Do not commit or push unless the user asked. When committing, commit only your own files (code, tests, and the final screenshots in `docs/screenshots/`), on `dev`.
4. Final report to the user (in the language the user wrote in):
   - What changed (files, feature/screen IDs).
   - Error gate results (format / analyze / test / runtime) with counts.
   - Screenshot list: final files, which were fixed in round 2+, which round-1 files were deleted.
   - Review findings and how each was fixed; anything not fixed or not verified, said plainly.
