import 'dart:io';

import 'server.dart';

Future<void> handleFakeCalendar(
  HttpRequest request,
  FakeCloudState state,
) async {
  sendNotImplemented(request, 'fake_calendar');
}
