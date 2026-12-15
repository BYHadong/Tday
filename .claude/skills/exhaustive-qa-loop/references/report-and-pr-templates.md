# Report and PR Templates

## 1. `TEST_REPORT_N.md` Structure
- **Header**: Date, target branch/commit, tested platforms & viewports.
- **Summary Table**: Platform, tested scope, discovered bug count, console/overflow error counts.
- **Previous-Round Fix Verification** (`N >= 2`): Bug ID, description, environment, PASS/FAIL.
- **Discovered Bugs Table**: ID (`RN-01`), classification (`[LOGIC]` / `[UI/UX]`), severity, screen, description, status.
- **UI/UX Before vs. After Comparison** (if any `[UI/UX]` fix occurred): Link `before.png` and `after.png`, state component, Before problem, exact change, After outcome.

## 2. `BUGFIX_REPORT_N.md` Structure
- **Header**: Date, PR URL, branch (`test/test-no-N` -> `dev`), commit SHA(s).
- **Fixed Bugs**: Bug ID, root cause, exact code fix, added unit/widget tests.
- **Error Gate & Build Results**: `format`, `analyze`, `test` counts, and platform build statuses.
- **UI/UX Before vs. After Comparison**: Same paired evidence and explanation.

## 3. `SUMMARY.md` Structure (On Zero-Bug Convergence)
- Campaign period, final converged round, final `dev` commit SHA.
- Round-by-round summary table (`Round 1..N`: bugs found, PRs merged, Error Gate & build status, outcome).
