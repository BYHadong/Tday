/// Centralized OAuth scope constants and alias normalization helpers.
abstract final class OAuthScopes {
  static const Set<String> googleBase = {'openid', 'email', 'profile'};
  static const Set<String> googleDrive = {
    'https://www.googleapis.com/auth/drive.file',
  };
  static const Set<String> googleCalendar = {
    'https://www.googleapis.com/auth/calendar.events',
    'https://www.googleapis.com/auth/calendar.calendarlist.readonly',
  };
  static const Set<String> googleTasks = {
    'https://www.googleapis.com/auth/tasks',
  };
  static const Set<String> gmailReadonly = {
    'https://www.googleapis.com/auth/gmail.readonly',
  };

  static const Set<String> msBase = {'offline_access', 'User.Read'};
  static const Set<String> oneDrive = {
    'Files.ReadWrite.AppFolder',
    'offline_access',
    'User.Read',
  };

  static String _normalize(String scope) {
    return switch (scope) {
      'https://www.googleapis.com/auth/userinfo.email' => 'email',
      'https://www.googleapis.com/auth/userinfo.profile' => 'profile',
      _ => scope,
    };
  }

  /// Returns `true` when [granted] covers every scope in [required],
  /// normalizing Google's `userinfo.email` / `userinfo.profile` aliases.
  static bool hasAllScopes(Set<String> granted, Set<String> required) {
    final normalizedGranted = granted.map(_normalize).toSet();
    for (final req in required) {
      if (!normalizedGranted.contains(_normalize(req))) {
        return false;
      }
    }
    return true;
  }
}
