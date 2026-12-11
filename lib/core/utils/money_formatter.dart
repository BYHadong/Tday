/// Formats integer KRW minor-unit amounts for UI display (e.g. `12,500원`).
String formatKrw(int amount, {bool showPlus = false}) {
  final isNegative = amount < 0;
  final absDigits = amount.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < absDigits.length; i++) {
    final reverseIndex = absDigits.length - i;
    if (i > 0 && reverseIndex % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(absDigits[i]);
  }
  final prefix = isNegative
      ? '-'
      : (showPlus && amount > 0)
      ? '+'
      : '';
  return '$prefix${buffer.toString()}원';
}
