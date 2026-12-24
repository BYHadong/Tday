import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Selected date shown on the Home dashboard (`null` defaults to today).
class HomeSelectedDateNotifier extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  void selectDate(DateTime date) {
    state = DateTime(date.year, date.month, date.day);
  }

  void resetToToday() {
    state = null;
  }
}

final homeSelectedDateProvider =
    NotifierProvider<HomeSelectedDateNotifier, DateTime?>(
      HomeSelectedDateNotifier.new,
    );
