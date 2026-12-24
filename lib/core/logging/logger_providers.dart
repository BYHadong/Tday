import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'structured_file_logger.dart';

/// Provides the active [StructuredFileLogger] instance (null in isolated tests
/// unless overridden).
final structuredFileLoggerProvider = Provider<StructuredFileLogger?>(
  (ref) => TdayLog.instance,
);
