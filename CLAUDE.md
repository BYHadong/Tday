@AGENTS.md

## Claude Code notes

- The workflow is the project skill `tday-dev` (`.claude/skills/tday-dev/SKILL.md`). Invoke it at the start of any coding task.
- For runtime errors, prefer the Dart MCP server (`get_runtime_errors`, `hot_reload`) when it is connected to the running app.
- For screenshots, `tool/capture_web.ps1` or the built-in browser pane both work; view every saved PNG with the Read tool before judging it.
