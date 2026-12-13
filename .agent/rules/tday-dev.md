---
trigger: always_on
---

# Tday development rules (always on)

Before writing or changing any code in this repository, read and follow
`.claude/skills/tday-dev/SKILL.md` and the files in
`.claude/skills/tday-dev/references/`. That skill is the single source of truth
for this repo and applies to Antigravity as well as Claude Code.

State management (Riverpod) and navigation (go_router) follow
`.claude/skills/tday-state-navigation/SKILL.md`: read it before changing how a
widget reads or writes data, adding a screen or route, or navigating.

Summary (the skill file has the details and wins on any conflict):

1. Plan from `docs/PROJECT_PLAN.md`, `docs/SCREEN_SPEC.md`, and the existing code.
2. Development round 1 following `references/clean-code.md`.
3. Error gate from `references/error-checks.md` must be fully green: `dart format`, `flutter analyze` (0 issues), `flutter test`, build, no runtime errors.
4. Run the app (default: `flutter run -d web-server --web-port 8787 --web-hostname 127.0.0.1`) and save round-1 screenshots to `docs/screenshots/` as `<task>__<screen>__<viewport>__<theme>__v1.png` (use `tool/capture_web.ps1` or the browser subagent).
5. Open and review every screenshot against the checklist in `references/screenshot-qa.md`.
6. If anything is wrong: development round 2, re-run the gate, re-capture only the changed screens as `__v2.png`, delete the matching `__v1.png`; keep `__v1.png` of screens you did not change.
7. Stop processes you started and report results honestly (what passed, what was not run, what is still open).
