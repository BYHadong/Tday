/// Tracks trips the app itself sends the user on outside the app — the
/// system file save/open picker, notification-access or app settings — so
/// coming back from them does not trigger the PIN lock.
///
/// A trip the app awaits ([run]) covers the whole wait plus a short grace
/// period, because the "resumed" lifecycle event can arrive just after the
/// platform call returns. A trip the app only starts ([expectReturn]) covers
/// the next return to the foreground.
class ExternalActivity {
  ExternalActivity({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// How long after an awaited trip ends a return still counts as part of it.
  static const Duration grace = Duration(seconds: 2);

  final DateTime Function() _clock;
  int _running = 0;
  DateTime? _lastEndedAt;
  bool _awaitingReturn = false;

  /// Runs [action], which shows a system screen and waits for its result.
  Future<T> run<T>(Future<T> Function() action) async {
    _running++;
    try {
      return await action();
    } finally {
      _running--;
      _lastEndedAt = _clock();
    }
  }

  /// Marks that the app just opened a system screen it does not wait for.
  void expectReturn() => _awaitingReturn = true;

  /// Whether the return to the foreground happening now comes back from a
  /// trip started by the app. Clears a pending [expectReturn].
  bool takeReturn() {
    final wasAwaiting = _awaitingReturn;
    _awaitingReturn = false;
    if (wasAwaiting || _running > 0) return true;
    final ended = _lastEndedAt;
    return ended != null && _clock().difference(ended) < grace;
  }
}

/// The app-wide [ExternalActivity], shared by the platform services and the
/// lifecycle handler that decides whether to lock.
final ExternalActivity externalActivity = ExternalActivity();
