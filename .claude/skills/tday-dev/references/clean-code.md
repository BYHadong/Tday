# Clean-code rules for Tday

These rules are mandatory. When a rule conflicts with existing code, follow the
rule in new code and mention the conflict in the report; do not mass-refactor
unrelated code.

## 1. General

- **Readable first.** Code is read far more than written. Prefer the obvious solution over the clever one.
- **Single responsibility.** One class = one reason to change. One function = one job.
- **Size limits (soft).** Function body <= 40 lines, `build()` <= 60 lines, file <= 300 lines. Over the limit means: extract.
- **No duplication.** If the same logic appears twice, extract it. Search for an existing helper before writing a new one.
- **No dead code.** No commented-out code, unused imports, unused parameters, or unreachable branches. Git keeps history.
- **No magic values.** Numbers, durations, strings and colors get a named constant or a design token.
- **Early return** instead of deep nesting. Max nesting depth 3.
- **Comments explain _why_, not _what_.** Public APIs get `///` doc comments with a one-sentence summary.
- **TODOs** must say what is missing and why it is deferred: `// TODO(tday): parse partial refunds once F-02 parser lands.` Never leave a TODO for something that is part of the current task.
- **Scope discipline.** Change only what the task needs. No drive-by renames or reformatting of untouched files.

## 2. Naming (Effective Dart)

- Types, enums, extensions: `UpperCamelCase`. Members, variables, constants: `lowerCamelCase`. Files and folders: `snake_case.dart`.
- Name by role: `...Screen` (routed page), `...View`/`...Section` (large part of a screen), `...Card`/`...Tile`/`...Chip` (small widgets), `...Repository`, `...Service`, `...Controller`/`...Notifier`.
- Booleans read as questions: `isSynced`, `hasBudget`, `canEdit`.
- Use domain words from `docs/PROJECT_PLAN.md` section 5.1 (`ActivityBlock`, `PaymentLog`, `Subscription`, `TodoSchedule`, `Category`, `LocationVisit`, ...). Do not invent synonyms.

## 3. Project structure

```
lib/
  main.dart                 # bootstrap only: error hooks, theme, root widget
  app/                      # root app widget, go_router config, shell, app-wide providers
  core/                     # framework-free helpers: result types, money, time, logging
  theme/                    # design tokens and ThemeData (TdayTheme, TdayColors, TdaySpace, ...)
  features/<feature>/
    domain/                 # pure Dart models and rules (no Flutter imports)
    data/                   # repositories, DB/DAO, platform channels, LAN sync
    presentation/           # screens, widgets, view-model/controller
test/                       # mirrors lib/ paths: test/features/<feature>/...
```

- Feature names follow the spec: `timeline` (F-01), `ledger` + `subscription` (F-02), `calendar` (F-03), `insights` + `search` (F-04), `settings` (F-05), `pairing`, `onboarding`.
- Dependencies point inward: `presentation -> domain <- data`. `domain` never imports Flutter, `data`, or `presentation`.
- A feature does not import another feature's `data/` or `presentation/`. Share through `core/` or a domain interface.
- Platform/native code (Kotlin `NotificationListenerService`, geofencing, SQLCipher, mDNS) sits behind a Dart interface in `data/` so it can be faked in tests and on desktop/web.

### State and navigation

- Widgets get data from Riverpod providers (`ref.watch(tdayStoreProvider)`), never from a `TdayStore` constructor parameter.
- Screens navigate with go_router (`context.go` / `context.push` + `TdayRoute`), never with callbacks passed down from the app.
- Full rules, file map and test helpers: `.claude/skills/tday-state-navigation/SKILL.md`.

## 4. Dart

- Sound null safety: no `!` unless the invariant is proven on the line above; prefer `?.`, `??`, pattern matching.
- Prefer `final`; use `const` constructors and literals wherever possible.
- Model data as immutable classes with value equality (`==`/`hashCode` or a codegen tool once adopted). Use `copyWith` for changes.
- Closed sets of cases are `enum` or `sealed class` with an exhaustive `switch` and no `default:` branch.
- No `dynamic` and no unchecked `as` casts from JSON - parse into typed models at the boundary.
- `async` code: always `await` or explicitly `unawaited(...)` a `Future`. Check `context.mounted` after an `await` before using `BuildContext`.
- No `print`. Use `debugPrint` for temporary debugging and remove it before the error gate, or `dart:developer` `log()` for intentional diagnostics.

## 5. Flutter UI

- **Extract widgets as classes**, not `Widget _buildX()` helper methods. Mark them `const` when possible.
- `build()` is pure: no I/O, no heavy computation, no formatting logic - prepare values in the controller/view-model.
- **Design tokens only.** Colors from `Theme.of(context).colorScheme` / `TdayColors`; spacing from `TdaySpace` (8pt grid); radii from `TdayRadius`; text from `TdayTypography` / `textTheme`. No `Color(0x...)`, `Colors.xxx`, or raw `EdgeInsets.all(13)` in feature code.
- **Numbers** (amounts, times, durations, counts) use tabular figures (the `TdayTextStyleX` extension / `FontFeature.tabularFigures()`).
- **Responsive by constraints**: use `LayoutBuilder` / `MediaQuery.sizeOf(context)` with the breakpoints 600 and 1024. Never branch on `Platform.isX` for layout.
  - Mobile: bottom 5-tab navigation, single column, bottom sheets.
  - Tablet: `NavigationRail` (72 px), 2 columns, master-detail.
  - Desktop: 240 px sidebar, multi-column grid, split views, data tables.
- Every screen handles **loading, empty, error, and content** states explicitly.
- Light and dark themes must both work; never assume a white background.
- Accessibility: tap targets >= 48x48, `Semantics`/`tooltip` on icon-only buttons, text must survive 1.3x text scale without overflow.
- Long lists use `ListView.builder` / slivers, never a `Column` of many children.
- User-facing text: Korean is the primary language. Keep strings out of widget logic (collect them in one place per feature, or in ARB files once localization is set up). Never hardcode the same string in two places.

## 6. Domain rules specific to Tday

- **Money**: store as `int` in the currency's minor unit (KRW has 0 decimals) plus a currency code. Never use `double` for money. Format only at the UI edge.
- **Time**: store `DateTime` in UTC; convert to local for display. Activity blocks are minute-granular and may cross midnight (`end` can be on the next day) - write tests for that case.
- **Clock injection**: code that depends on "now" takes a clock/`DateTime Function()` parameter so tests are deterministic.
- **AI vs user data**: records produced by the local LLM carry `source_version` (AI draft vs user edit). Never overwrite a user edit with an AI result.
- **Privacy**: no HTTP calls to external hosts, no analytics/crash-reporting SDKs, no ad SDKs. Never log raw notification text, amounts, locations, or other personal data - log IDs and counts only.
- **Secrets**: no keys, tokens, or certificates in source. BYOK keys are entered by the user at runtime and stored in secure storage.

## 7. Errors

- Never swallow exceptions: no empty `catch`, no `catch (_) {}` without a comment explaining why ignoring is correct.
- Catch at boundaries (repository, platform channel, LAN client, LLM client) and convert to typed failures/results; the UI shows a user-facing message, not `e.toString()`.
- Validate external input (notification text, LLM JSON output, imported Excel/CSV) at the boundary; treat it as untrusted.

## 8. Tests

- Pure logic (`domain/`, `core/`, parsers, money/time math) -> unit tests with `package:test`/`flutter_test`.
- New widgets/screens -> widget tests covering content + empty/error states, and at least one narrow (390) and one wide (1440) layout.
- Test names describe behaviour: `test('cancelled payment is subtracted from the daily total', ...)`.
- Fakes over mocks for repositories; no real network, no real clock, no real file system in unit tests.

## 9. Dependencies

- Add a package only when it removes real complexity. Prefer well-maintained packages with a compatible license (the app ships commercially - avoid copyleft/non-commercial licenses).
- Pin with caret ranges in `pubspec.yaml`; commit `pubspec.lock`. Run `flutter pub get` after changes.
- Lint suppressions (`// ignore: ...`) need a one-line justification next to them.
