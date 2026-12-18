# Error gate

Run all steps from the repository root (`D:\project\tday\Tday`). The gate is
green only when **every** step passes. After any fix, re-run the gate from
step 1.

## 1. Dependencies resolve

```powershell
flutter pub get
```

Pass: exits 0. If it fails with a version conflict, fix the constraint - do not delete `pubspec.lock` blindly.

## 2. Formatting

```powershell
dart format lib test
dart format --output=none --set-exit-if-changed lib test
```

Pass: the second command exits 0. Format only files you touched if the user has uncommitted work in other files (`dart format <your files>`).

## 3. Static analysis

```powershell
flutter analyze
```

Pass: `No issues found!` - zero errors, zero warnings, **zero infos**. Fix the code; do not add `// ignore:` or edit `analysis_options.yaml` to silence a finding unless the finding is a false positive, and then justify it in a comment and in the report. `dart fix --apply` may be used for mechanical fixes; review its diff.

## 4. Tests

```powershell
flutter test
```

Pass: all tests pass, none skipped without a reason. A failing pre-existing test is still a failure: fix it if your change broke it; if it was already failing before your change, report it explicitly.

## 5. Build check (when the change can affect a build)

Run the build for each platform the change touches:

| Change touches | Command |
| :--- | :--- |
| Any Dart/UI code (default) | `flutter build windows --debug` and `flutter build apk --debug` |
| `android/`, Kotlin, permissions, Gradle, native plugins | `flutter build apk --debug` |
| `windows/` or a desktop plugin | `flutter build windows --debug` |

Do not run `flutter build web`: Tday ships only on Android and desktop. Run the APK build in a normal terminal if Gradle fails in the agent's shell.

Pass: build exits 0 with no errors.

## 6. Runtime check (during the screenshot phase)

While the app runs (see `screenshot-qa.md`), read the run log / console. Any of these is a defect that must be fixed before the task is done:

- Uncaught exceptions, `FlutterError`, red error screens, `Another exception was thrown`
- `A RenderFlex overflowed by ...`, `RenderBox was not laid out`, unbounded constraints errors
- `setState() called after dispose()`, `Looking up a deactivated widget's ancestor`
- Failed asset/font loads (missing glyphs show as empty boxes for Korean text)

Ways to read runtime errors:

- **Claude Code**: if the Dart MCP server is connected, use its `get_runtime_errors` tool on the running app; otherwise read the `flutter run` output you redirected to a log file.
- **Antigravity / other agents**: read the terminal running `flutter run`.

## Reporting

Report each step as `PASS` / `FAIL` / `NOT RUN (reason)` with counts (e.g. `analyze: 0 issues`, `test: 14 passed`). Never write PASS for a step you did not run.
