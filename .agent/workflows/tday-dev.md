---
description: Tday development workflow - clean code, error gate, two-round screenshot QA saved to docs/screenshots
---

1. Read `.claude/skills/tday-dev/SKILL.md` completely, then the three files in `.claude/skills/tday-dev/references/`, and `.claude/skills/tday-state-navigation/SKILL.md` when the task touches state, screens, routes or navigation.
2. Read the parts of `docs/PROJECT_PLAN.md` and `docs/SCREEN_SPEC.md` that the task touches, run `git status`, and write a short plan (files, screens `SCR-xxx`, tests).
3. Implement development round 1 following `references/clean-code.md`, with tests.
4. Run the error gate in `references/error-checks.md` until every step passes.
5. Start the app with `flutter run -d web-server --web-port 8787 --web-hostname 127.0.0.1` (or a native device when the feature needs it) and watch its output for runtime errors.
6. Capture every affected screen (mobile + desktop, light + dark) to `docs/screenshots/<task>__<screen>__<viewport>__<theme>__v1.png` with `tool/capture_web.ps1` or the browser subagent.
7. Open and review each screenshot against the checklist in `references/screenshot-qa.md`; list every finding.
8. If there are findings: fix them (round 2), re-run the error gate, re-capture only the changed screens as `__v2.png`, and delete the `__v1.png` they replace. Keep `__v1.png` for screens not changed. Review again (at most up to `v3`).
9. Stop the processes you started and report: changes, gate results, final screenshot list, deleted round-1 files, open issues.
