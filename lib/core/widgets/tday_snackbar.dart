import 'package:material_ui/material_ui.dart';

/// Default auto-dismiss duration for all SnackBars in Tday.
const Duration kTdaySnackBarDuration = Duration(seconds: 1);

/// Hides any active SnackBar and displays a new non-stacking SnackBar that
/// auto-dismisses after [duration] (default: 1 second).
void showTdaySnackBar(
  BuildContext context, {
  required String message,
  SnackBarAction? action,
  Duration duration = kTdaySnackBarDuration,
}) {
  showTdayMessengerSnackBar(
    ScaffoldMessenger.maybeOf(context),
    message: message,
    action: action,
    duration: duration,
  );
}

/// Variant of [showTdaySnackBar] accepting a pre-captured [ScaffoldMessengerState]
/// (useful when showing feedback immediately after `Navigator.pop()`).
void showTdayMessengerSnackBar(
  ScaffoldMessengerState? messenger, {
  required String message,
  SnackBarAction? action,
  Duration duration = kTdaySnackBarDuration,
}) {
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), duration: duration, action: action),
    );
}
