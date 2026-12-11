# Screenshot QA loop

Screenshots prove the change works in the real running app and let you catch
visual defects that tests miss. They are saved in the repository so the user
can review them.

## 1. Where and how to name

- Folder: `docs/screenshots/` (absolute: `D:\project\tday\Tday\docs\screenshots\`). Create it if missing.
- File name: `<task-slug>__<screen>__<viewport>__<theme>__v<round>.png`
  - `task-slug`: short kebab-case name of the task, e.g. `home-dashboard`, `ledger-cancel-fix`.
  - `screen`: screen ID + short name from `docs/SCREEN_SPEC.md`, e.g. `scr003-home`, `scr005-ledger`. Use a short kebab name if the screen has no ID.
  - `viewport`: `mobile` (390x844), `tablet` (834x1194), `desktop` (1440x900).
  - `theme`: `light` or `dark`.
  - `round`: `v1` for the first development round, `v2` for the second, `v3` for the third.
- Example: `docs/screenshots/home-dashboard__scr003-home__mobile__dark__v1.png`

## 2. What to capture

For every screen the task adds or visibly changes, capture:

| Viewport | Light | Dark |
| :--- | :---: | :---: |
| mobile (390x844) | required | required |
| desktop (1440x900) | required | required |
| tablet (834x1194) | when the screen has a tablet layout | optional |

Also capture the non-happy states you built (empty, error, loading) at least once (mobile, light), e.g. `...__scr005-ledger-empty__mobile__light__v1.png`.

If the change has no visible UI (pure logic), capture the screen that surfaces the result. If nothing on screen reflects it yet, skip screenshots and say so in the report.

## 3. Run the app

Default target is **web**, because it renders every breakpoint and theme quickly on this Windows machine:

```powershell
flutter run -d web-server --web-port 8787 --web-hostname 127.0.0.1
```

Run it in the background (or a separate terminal) and send its output to a log file you can read for runtime errors. Wait until the log says the app is being served, then capture.

Use a native target instead when the feature does not exist on web (Android notification listener, geofencing, SQLCipher, mDNS, file pickers, desktop window behaviour):

- **Android emulator/device**: `flutter run -d <deviceId>`, then
  `flutter screenshot -d <deviceId> -o docs/screenshots/<name>.png`
  (or `adb -s <deviceId> exec-out screencap -p > docs/screenshots/<name>.png`). List devices with `flutter devices` / `flutter emulators`.
- **Windows desktop**: `flutter run -d windows`, resize the window to the target viewport, and capture the app window with your agent's screen-capture tool.

## 4. Capture (web)

### Option A - helper script (works for every agent)

`tool/capture_web.ps1` drives headless Chrome/Edge with the exact artboard size and the requested color scheme:

```powershell
./tool/capture_web.ps1 -Out docs/screenshots/<name>.png -Viewport mobile  -Theme light
./tool/capture_web.ps1 -Out docs/screenshots/<name>.png -Viewport desktop -Theme dark
./tool/capture_web.ps1 -Out docs/screenshots/<name>.png -Viewport mobile  -Url "http://127.0.0.1:8787/#/ledger"
```

- `-Url` selects the screen (route). `-WaitSeconds` (default 6) adds settle time.
- Theme switching works through `prefers-color-scheme`, so the app must use `ThemeMode.system` (current default) or follow the platform brightness.
- The script waits for Flutter to mount; the first load of a debug build is slow, so the first capture can take up to a minute.
- It captures the first frame state at that URL. Screens reachable only through taps (dialogs, bottom sheets, a selected tab) need Option B or a route/query parameter that opens them.

### Option B - the agent's own browser

- **Claude Code**: built-in browser pane (`navigate` to the URL, `resize_window` to the viewport, `computer` screenshot) or Claude in Chrome. Save the image to the file path above.
- **Antigravity**: the browser subagent - open the URL, set the window/viewport size, interact, and save the screenshot to the file path above.

Whatever the method, the saved PNG must be the real rendered app at the named viewport.

## 5. Review checklist

Open every image and check:

- [ ] No overflow stripes (yellow/black), no red error screen, no clipped or overlapping text or widgets.
- [ ] Layout matches the breakpoint: bottom navigation on mobile, `NavigationRail` on tablet, sidebar on desktop; no stretched mobile layout on desktop and no squeezed desktop layout on mobile.
- [ ] Content matches the screen spec in `docs/SCREEN_SPEC.md` (sections, order, labels, badges such as the AI-draft badge).
- [ ] Colors, radii, spacing look like the design tokens (8pt grid, 16 px card radius, primary color for CTAs); nothing looks like a default Material placeholder.
- [ ] Dark mode: readable contrast everywhere, no white cards or black text left over from light mode.
- [ ] Korean text renders (no tofu boxes), no awkward line breaks or truncation of key labels.
- [ ] Numbers (amounts, times) are aligned and formatted (`12,500원`, `13:10`), tabular figures.
- [ ] Empty/error/loading states look intentional, with guidance text.
- [ ] Nothing left over from development: debug text, placeholder `Lorem`, counter demo, test data that should not be there. (The `DEBUG` corner banner from debug builds is acceptable.)

Record findings as `screen / viewport / theme - problem - planned fix`. An unchecked box is a finding.

## 6. Round management (the delete rule)

1. Round 1: capture everything as `__v1.png`, review.
2. If round 1 has findings: fix them (round 2), re-run the error gate, re-capture **only the changed screens** as `__v2.png`.
3. For each new `__v2.png`, delete the matching `__v1.png` (same task, screen, viewport, theme).
4. Screens not touched in round 2 keep their `__v1.png` - do not re-capture or rename them.
5. Same rule for `__v3` replacing `__v2`. Stop after `v3` and report open issues.
6. Before finishing, list `docs/screenshots/` and verify: exactly one file per `task x screen x viewport x theme`, all of them reviewed, none blank.

Delete only screenshot files this task created. Never delete other tasks' screenshots or any other file in `docs/`.

## 7. Clean up

Stop the `flutter run` / web-server process and any emulator or browser you started. Leave the user's own running processes alone.
