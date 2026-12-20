/// Centralized OAuth scope constants and alias normalization helpers.
abstract final class OAuthScopes {
  static const Set<String> googleBase = {'openid', 'email', 'profile'};
  static const Set<String> googleDrive = {
    'https://www.googleapis.com/auth/drive.file',
  };
  static const Set<String> googleCalendarEvents = {
    'https://www.googleapis.com/auth/calendar.events',
  };
  static const Set<String> googleCalendarList = {
    'https://www.googleapis.com/auth/calendar.calendarlist.readonly',
  };
  static const Set<String> googleCalendar = {
    ...googleCalendarEvents,
    ...googleCalendarList,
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

  static const Map<String, Set<String>> _supersetScopes = {
    'https://www.googleapis.com/auth/calendar': {
      'https://www.googleapis.com/auth/calendar.events',
      'https://www.googleapis.com/auth/calendar.readonly',
      'https://www.googleapis.com/auth/calendar.calendarlist.readonly',
    },
    'https://www.googleapis.com/auth/calendar.readonly': {
      'https://www.googleapis.com/auth/calendar.calendarlist.readonly',
    },
    'https://www.googleapis.com/auth/drive': {
      'https://www.googleapis.com/auth/drive.file',
    },
    'https://mail.google.com/': {
      'https://www.googleapis.com/auth/gmail.readonly',
    },
    'https://www.googleapis.com/auth/gmail.modify': {
      'https://www.googleapis.com/auth/gmail.readonly',
    },
  };

  static Set<String> _expandGranted(Set<String> granted) {
    final expanded = <String>{};
    for (final raw in granted) {
      final norm = _normalize(raw);
      expanded.add(norm);
      final implied = _supersetScopes[norm];
      if (implied != null) {
        expanded.addAll(implied);
      }
    }
    return expanded;
  }

  /// Returns `true` when [granted] covers every scope in [required],
  /// normalizing Google's `userinfo.email` / `userinfo.profile` aliases
  /// and superset scope hierarchies.
  static bool hasAllScopes(Set<String> granted, Set<String> required) {
    final expandedGranted = _expandGranted(granted);
    for (final req in required) {
      if (!expandedGranted.contains(_normalize(req))) {
        return false;
      }
    }
    return true;
  }

  /// Returns the subset of [required] scopes not covered by [granted].
  static Set<String> missingScopes(Set<String> granted, Set<String> required) {
    final expandedGranted = _expandGranted(granted);
    return {
      for (final req in required)
        if (!expandedGranted.contains(_normalize(req))) req,
    };
  }
}
