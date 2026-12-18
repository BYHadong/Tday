@AGENTS.md

## Claude Code notes

- The workflow is the project skill `tday-dev` (`.claude/skills/tday-dev/SKILL.md`). Invoke it at the start of any coding task.
- For runtime errors, prefer the Dart MCP server (`get_runtime_errors`, `hot_reload`) when it is connected to the running app.
- Screenshots come from the Windows debug app (computer use) and the Android debug app (`flutter screenshot` / `adb`), never from a web build; view every saved PNG with the Read tool before judging it.
