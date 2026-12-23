import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared state between the Desktop Shell Top Bar and [CalendarScreen].
class CalendarShellState {
  const CalendarShellState({
    required this.focusedMonth,
    this.isWeekly = false,
    this.profileDropdownOpen = false,
    this.pickedDate,
  });

  final DateTime focusedMonth;
  final bool isWeekly;
  final bool profileDropdownOpen;
  final DateTime? pickedDate;

  CalendarShellState copyWith({
    DateTime? focusedMonth,
    bool? isWeekly,
    bool? profileDropdownOpen,
    DateTime? pickedDate,
  }) {
    return CalendarShellState(
      focusedMonth: focusedMonth ?? this.focusedMonth,
      isWeekly: isWeekly ?? this.isWeekly,
      profileDropdownOpen: profileDropdownOpen ?? this.profileDropdownOpen,
      pickedDate: pickedDate ?? this.pickedDate,
    );
  }
}

class CalendarShellNotifier extends Notifier<CalendarShellState> {
  @override
  CalendarShellState build() {
    final now = DateTime.now().toLocal();
    return CalendarShellState(focusedMonth: DateTime(now.year, now.month, 1));
  }

  void setFocusedMonth(DateTime month) {
    state = state.copyWith(focusedMonth: DateTime(month.year, month.month, 1));
  }

  void changeMonth(int delta) {
    state = state.copyWith(
      focusedMonth: DateTime(
        state.focusedMonth.year,
        state.focusedMonth.month + delta,
        1,
      ),
    );
  }

  void jumpToday(DateTime today) {
    final normalized = DateTime(today.year, today.month, today.day);
    state = state.copyWith(
      focusedMonth: DateTime(today.year, today.month, 1),
      pickedDate: normalized,
    );
  }

  void selectDate(DateTime date) {
    final normalized = DateTime(date.year, date.month, date.day);
    state = state.copyWith(
      focusedMonth: DateTime(date.year, date.month, 1),
      pickedDate: normalized,
    );
  }

  void setWeekly(bool value) {
    state = state.copyWith(isWeekly: value);
  }

  void toggleProfileDropdown() {
    state = state.copyWith(profileDropdownOpen: !state.profileDropdownOpen);
  }

  void closeProfileDropdown() {
    if (state.profileDropdownOpen) {
      state = state.copyWith(profileDropdownOpen: false);
    }
  }
}

final calendarShellProvider =
    NotifierProvider<CalendarShellNotifier, CalendarShellState>(
      CalendarShellNotifier.new,
    );
