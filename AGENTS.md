# Tday - instructions for AI coding agents

Tday is a privacy-first AI lifelog app built with Flutter (Android-first mobile
collector + desktop hub running a local LLM). Product spec: `docs/PROJECT_PLAN.md`.
Screen spec: `docs/SCREEN_SPEC.md`.

## Mandatory workflow

For **every** task that writes or changes code, read and follow
`.claude/skills/tday-dev/SKILL.md` and its `references/` files. It is the single
source of truth for this repo's process and applies to every agent (Claude Code,
Antigravity, others):

1. Plan from the spec and the existing code.
2. Development round 1 following `references/clean-code.md`.
3. Error gate (`references/error-checks.md`): format, `flutter analyze` with 0 issues, `flutter test`, build, runtime errors.
4. Run the Windows and Android debug apps and save round-1 screenshots to `docs/screenshots/` (`references/screenshot-qa.md`). No web builds or web screenshots.
5. Review every screenshot; if anything looks wrong, development round 2, re-capture only changed screens as `v2`, delete their `v1`, keep unchanged `v1`.
6. Report results honestly, including anything not run or not fixed.

## Ground rules

- Work on the `dev` branch. Do not commit or push unless the user asks.
- Never touch or commit uncommitted changes that are not yours.
- No unconsented network calls to external servers; opt-in user-initiated external calls (cloud backup, Google Workspace, BYOK LLM) are allowed only after explicit consent; no analytics/ads SDKs; never log personal data or secrets.
- Money is `int` minor units; UI uses design tokens from `lib/theme/` only.
- State: Riverpod (`tdayStoreProvider`, `Notifier`s). Navigation: go_router (`TdayRoute` + `context.go`/`context.push`). Rules: `.claude/skills/tday-state-navigation/SKILL.md`.
- Reply to the user in the language they used.
- Release builds (Android APK + Windows desktop zip) are built and published with
  `./tool/release.ps1` (build, APK signature check, one GitHub release with both
  files). Whenever you build a release APK or desktop app for the user, publish it
  this way instead of a bare `flutter build apk` / `flutter build windows`. Run it
  from a normal terminal; `-DryRun` builds without publishing, `-Platform android`
  limits it to one platform.
