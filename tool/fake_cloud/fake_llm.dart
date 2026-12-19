import 'dart:io';

import 'server.dart';

Future<void> handleFakeLlm(HttpRequest request, FakeCloudState state) async {
  sendNotImplemented(request, 'fake_llm');
}
