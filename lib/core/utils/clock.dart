/// Injected clock function returning current UTC [DateTime].
typedef Clock = DateTime Function();

/// Default production clock returning `DateTime.now().toUtc()`.
DateTime defaultClock() => DateTime.now().toUtc();
