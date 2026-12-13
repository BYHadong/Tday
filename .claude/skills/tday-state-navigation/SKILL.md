---
name: tday-state-navigation
description: State management (Riverpod 3) and navigation (go_router 18) rules for the Tday Flutter app. Use it whenever a change reads or writes app data from a widget, adds or changes a screen or route, moves between screens, touches onboarding / PIN lock / theme / screen-state (?state=) behaviour, or writes a widget test that needs providers or a router. Read it together with the tday-dev skill, which stays the overall workflow.
---

# Tday state management and navigation

Tday uses **flutter_riverpod 3** for state and dependency injection and
**go_router 18** for navigation. Both are wired once at the app root; feature
code only *uses* them. Do not add another state library (Provider, BLoC, GetX)
or another routing approach (`Navigator.push` of screens, a hand-made history
stack, `onOpenX` callbacks passed down from the app).

## 1. Where things live

| File | Role |
| :--- | :--- |
| `lib/main.dart` | Loads the vault, builds the `TdayStore`, runs `ProviderScope(overrides: [tdayStoreSourceProvider.overrideWithValue(store)], child: TdayApp())`. |
| `lib/core/data/tday_store.dart` | `TdayStore` (`ChangeNotifier`): all app data, every mutation, persistence. The only write path for data. |
| `lib/core/data/tday_store_provider.dart` | `tdayStoreSourceProvider` (the instance, overridable) and `tdayStoreProvider` (what widgets watch; re-notifies on every store change). |
| `lib/core/navigation/tday_routes.dart` | `TdayRoute` path constants (`/home`, `/ledger`, ...), `normalize()`, `stateModeOf()`. |
| `lib/core/navigation/ui_state_mode_provider.dart` | `uiStateModeProvider` (content / empty / loading / error) and `initialDeepLinkProvider`. |
| `lib/app/app_lock.dart` | `appLockProvider`: PIN lock state (locked on cold start with a PIN, again on resume). |
| `lib/app/tday_router.dart` | `tdayRouterProvider` (the one `GoRouter`), `tdayRoutes`, `tdayRedirect`, `tdayInitialLocation`. |
| `lib/app/tday_shell.dart` | `TdayShell`: adaptive bottom bar / rail / sidebar around every shell route, back-to-home handling. |
| `lib/app/tday_app.dart` | `MaterialApp.router`, theme from the store, lifecycle -> `lockIfEnabled()`. |

Features import `core/data/data.dart` and `core/navigation/navigation.dart`,
never `lib/app/`.

## 2. State rules (Riverpod)

1. **Routed screens are `ConsumerWidget` / `ConsumerStatefulWidget`** and get
   data from providers, not from constructor parameters. A screen constructor
   holds only test seams (`clock`, a platform service, `isDesktopOverride`).
2. **Read for display with `ref.watch`, act with `ref.read`:**
   ```dart
   final store = ref.watch(tdayStoreProvider);                 // rebuild on any change
   final pending = ref.watch(
     tdayStoreProvider.select((s) => s.pendingQueueCount),     // rebuild only for this value
   );
   onPressed: () => ref.read(tdayStoreProvider).addQuickNote(text);
   ```
   In a `ConsumerState`, a getter keeps call sites short:
   `TdayStore get _store => ref.read(tdayStoreProvider);` and the build method
   (or a `Consumer` builder) calls `ref.watch(tdayStoreProvider)` once.
3. **Never `ref.watch` outside `build`** (callbacks, `initState`, async code
   use `ref.read`). Never keep a `TdayStore` in a field of a widget.
4. **Data changes go through `TdayStore` methods**, which persist and notify.
   Do not mutate lists returned by the store. A new kind of data gets a new
   field + methods + `toJson`/`loadFromJson` support in `TdayStore`.
5. **UI-only or session state is a `Notifier`**, not a store field:
   `uiStateModeProvider`, `appLockProvider`. Pattern:
   ```dart
   class FooNotifier extends Notifier<Foo> {
     @override
     Foo build() => const Foo();
     void change(Foo next) => state = next;
   }
   final fooProvider = NotifierProvider<FooNotifier, Foo>(FooNotifier.new);
   ```
   Keep `build()` free of side effects; read other providers with `ref.read`
   in `build()` only when the value must not rebuild the notifier.
6. **Screen states**: every screen passes
   `ref.watch(uiStateModeProvider)` to `TdayStateView`; retry buttons call
   `ref.read(uiStateModeProvider.notifier).set(UiStateMode.content)`.
7. **Do not change a provider while widgets build** (Riverpod throws
   "Tried to modify a provider while the widget tree was building"). React to
   router/lifecycle events in listeners, deferring with `scheduleMicrotask` if
   the event can fire during a build (see `syncStateMode` in `tday_router.dart`).
8. Pass plain values or the store *down* to private child widgets of the same
   screen when that is simpler; a public, reusable widget should take plain
   values and callbacks, not the store.

## 3. Navigation rules (go_router)

1. **Paths only from `TdayRoute`.** Never write `'/ledger'` in feature code.
2. **`context.go(path)`** for top-level destinations (a bottom-bar tab or
   sidebar item: home, calendar, timeline, ledger, stats, search, settings) and
   for switching between ledger and stats. It replaces the stack.
3. **`context.push(path)`** for a screen the user comes back from: export /
   import, categories, LLM settings, pairing, onboarding opened from settings,
   stats opened from a home card, a source opened from AI search.
4. **`Navigator.of(context).pop()`** stays correct for dialogs and bottom
   sheets only. To leave a pushed screen use `context.pop()`.
5. **Back button**: inside a pushed screen it pops; on a tab other than home
   `TdayShell` sends it to home; on home it leaves the app. Do not add another
   `PopScope` around a screen unless the screen has unsaved input.
6. **New screen checklist**:
   1. Add the path to `TdayRoute`.
   2. Add a `_page(TdayRoute.x, const XScreen())` entry inside the `ShellRoute`
      in `tdayRoutes` (or a top-level `GoRoute` if it must hide the shell,
      like onboarding and the lock screen).
   3. If it is a sidebar/bottom-bar destination, add it to the nav item lists
      and the selected-index mapping in `tday_shell.dart`.
   4. Navigate to it with `context.go` / `context.push` per rules 2-3.
   5. Add a router test (section 5).
7. **Guards live in the router**: the PIN lock is `tdayRedirect` (driven by
   `appLockProvider` through `refreshListenable`); onboarding-first-launch is
   `tdayInitialLocation`. Screens never decide where the app starts.
8. **Deep links / QA**: `#/ledger?state=empty` opens a screen in a forced
   state (web and `TdayApp` tests via `initialDeepLinkProvider`). Keep this
   working when touching routing; `tool/capture_web.ps1` depends on it.

## 4. Things that are wrong in this repo

- `ListenableBuilder(listenable: store, ...)` or `store.addListener` in a widget.
- A screen with a `TdayStore store` constructor parameter.
- `onOpenX` / `onNavigate` callbacks passed from the app down to a screen.
- `setState` to show a different screen, or a manual route history list.
- `Navigator.push(MaterialPageRoute(...))` to open a screen.
- Changing a provider inside `build`, or `ref.watch` in a callback.

## 5. Tests

Helpers are in `test/helpers/tday_test_app.dart`:

```dart
// Screen with providers (store and screen state injected):
await tester.pumpTday(_wrap(const LedgerScreen()), store: store, mode: UiStateMode.empty);

// Change the screen state of what is already pumped:
tester.setTdayUiState(UiStateMode.error);
await tester.pump();

// Screen that navigates: stub router, then check where it went:
final router = await tester.pumpRoutedScreen(const StatsScreen(), store: store);
await tester.tap(find.text('리포트 내보내기'));
await tester.pumpAndSettle();
expect(currentPath(router), TdayRoute.exportImport);

// Whole app (router + shell + redirects) at a deep link:
await tester.pumpWidget(tdayRoutedApp(deepLink: '#/settings', store: store));
await tester.binding.handlePopRoute(); // Android back
```

- Pure routing rules (`tdayRedirect`, `tdayInitialLocation`) get plain unit
  tests; see `test/app/tday_router_test.dart`.
- Override `tdayStoreSourceProvider` (not `tdayStoreProvider`) to inject a
  store, so watchers still get change notifications.
- Never re-pump a different `ProviderScope` with changed overrides in one test;
  change state through the notifier instead (`setTdayUiState`).

## 6. Review checklist for a change

- [ ] No screen takes a `TdayStore` or a navigation callback in its constructor.
- [ ] Every data read in `build` is `ref.watch` (or `select`); every action is `ref.read`.
- [ ] Every navigation uses `TdayRoute` + `context.go` / `context.push` per section 3.
- [ ] New routes are in `tdayRoutes`, the shell mapping, and a router test.
- [ ] `flutter analyze` 0 issues and `flutter test` green (tday-dev error gate).
