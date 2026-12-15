---
name: exhaustive-qa-loop
description: End-to-end, multi-round exhaustive QA and bug-fix convergence loop for cross-platform apps (Mobile + Desktop/Tablet, Light + Dark). Use when running a full pre-release or post-milestone QA campaign that requires hands-on end-user persona testing with diverse inputs, per-round test reports, immediate halt-on-bug fixing, mandatory UI/UX before/after screenshots on dedicated PR branches, and strict zero-bug convergence.
---

# Exhaustive QA Loop (`exhaustive-qa-loop`)

Run iterative `1..N` QA rounds until a full round completes with **zero bugs** across all platforms, viewports, and themes.

## 1. Core Principles

- **End-User Persona**: Test as a demanding real user, not just a smoke check. Exercise every screen, dialog, sheet, navigation path, and persistence boundary.
- **Diverse Inputs**: Always test with multilingual text, emojis, long strings, special characters/escaping, numeric/date/midnight boundaries, real dataset imports, and cold-restart persistence (see `references/diverse-input-catalog.md`).
- **Dual-Platform Execution**: Every round must cover both:
  - **Mobile** (e.g., `390x844` viewport and/or Android emulator/device) in Light & Dark modes.
  - **Desktop & Tablet** (e.g., `1440x900` Desktop, `834x1194` Tablet, plus native desktop binary) in Light & Dark modes.
- **Immediate Halt-on-Bug**: If Round `N` discovers `>= 1` bug(s), halt Round `N+1`, fix all Round `N` bugs, rebuild all targets, and only then start Round `N+1`.
- **Strict Zero-Bug Convergence**: Exit the loop only when Round `N` finds **0 bugs** and **0 runtime/console/overflow errors** across both platforms.

## 2. Per-Round Workflow (`N = 1, 2, ...`)

### Step 1: Execute Dual-Platform QA
1. Run Mobile QA and Desktop/Tablet QA against the latest `dev` build.
2. Record all tested scenarios, input strings, console/overflow counts, and screenshots.
3. Produce per-platform findings (`mobile_findings.md`, `desktop_findings.md`).

### Step 2: Write Official Round `N` Test Report
1. Verify every reported bug against source code and deduplicate overlapping findings.
2. Assign sequential IDs (`R1-01`, `R1-02`, ...; `R2-01`, ...), and classify each bug as `[LOGIC]` or `[UI/UX]`.
3. Write `TEST_REPORT_N.md` (see `references/report-and-pr-templates.md`).

### Step 3: Evaluate Convergence
- **If 0 bugs found**:
  - Write `SUMMARY.md` covering Rounds `1..N`.
  - Do **not** create any branch or PR.
  - Mark the campaign **CONVERGED** and exit.
- **If >= 1 bugs found**:
  - **Step 3A — Pure `[LOGIC]` fixes on `dev`**:
    1. Ensure `dev` is checked out and clean.
    2. Implement domain/data/parser/store fixes + unit tests.
    3. Run full Error Gate (`format`, `analyze`, `test`).
    4. Commit and push to `dev`.
  - **Step 3B — Mandatory `[UI/UX]` Git & PR Protocol**:
    1. Push all prior work to `dev`.
    2. Capture **Before** screenshots on `dev` (`roundN__<bug-id>__before.png`) before editing UI code.
    3. Create branch `test/test-no-N` (where `N` is the integer round number).
    4. Implement UI/UX fixes + widget tests.
    5. Run full Error Gate (`format`, `analyze`, `test`) and rebuild all target platforms.
    6. Capture **After** screenshots from the rebuilt app under identical viewport/theme/input state (`roundN__<bug-id>__after.png`) and visually inspect both Before and After images.
    7. Commit, push `test/test-no-N`, open a GitHub PR targeting `dev`, merge the PR (`--merge --delete-branch`), and pull updated `dev`.
  - **Step 3C — Write Bugfix Report & Before/After Comparison**:
    - Write `BUGFIX_REPORT_N.md` with root causes, fixes, tests, Error Gate/build results, commit SHAs, and PR URL.
    - Include a side-by-side **Before vs. After** section in both `TEST_REPORT_N.md` and `BUGFIX_REPORT_N.md` explaining: (1) changed screen/component, (2) problem shown in Before, (3) exact UI/UX modification, and (4) resulting user outcome in After.

### Step 4: Clean Up & Proceed
- Stop any local HTTP servers, headless browsers, or emulators started during the round.
- Verify `git status -sb` is `## dev...origin/dev` clean, then start Round `N+1`.
