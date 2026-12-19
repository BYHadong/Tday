import 'dart:convert';
import 'dart:io';

import 'fake_calendar.dart';
import 'fake_drive.dart';
import 'fake_gmail.dart';
import 'fake_llm.dart';
import 'fake_oauth.dart';
import 'fake_onedrive.dart';
import 'fake_tasks.dart';

/// Shared in-memory state and error-injection controller for the fake cloud.
class FakeCloudState {
  int? injectStatus;
  int injectCount = 0;

  void reset() {
    injectStatus = null;
    injectCount = 0;
  }

  /// Returns `true` if an injected error response was sent.
  bool maybeInjectError(HttpRequest request) {
    if (injectStatus != null && injectCount > 0) {
      final status = injectStatus!;
      injectCount--;
      if (injectCount <= 0) {
        injectStatus = null;
      }
      sendJson(request.response, status, {
        'error': {
          'code': status,
          'message': 'Injected fake_cloud error $status',
        },
      });
      return true;
    }
    return false;
  }
}

void sendJson(HttpResponse response, int status, Object? body) {
  response.statusCode = status;
  response.headers.contentType = ContentType.json;
  response.write(jsonEncode(body));
  response.close();
}

void sendNotImplemented(HttpRequest request, String handlerName) {
  sendJson(request.response, HttpStatus.notImplemented, {
    'error': 'Stub handler $handlerName: ${request.method} ${request.uri.path}',
  });
}

Future<void> main(List<String> args) async {
  var port = 8780;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--port' && i + 1 < args.length) {
      port = int.tryParse(args[i + 1]) ?? port;
    }
  }

  final state = FakeCloudState();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln('fake_cloud listening on http://127.0.0.1:$port');

  await for (final request in server) {
    final path = request.uri.path;
    stdout.writeln('[fake_cloud] ${request.method} $path');

    if (request.method == 'GET' && path == '/__reset') {
      state.reset();
      sendJson(request.response, HttpStatus.ok, {'ok': true});
      continue;
    }
    if (request.method == 'POST' && path == '/__fail') {
      final status =
          int.tryParse(request.uri.queryParameters['status'] ?? '') ?? 500;
      final count =
          int.tryParse(request.uri.queryParameters['count'] ?? '') ?? 1;
      state.injectStatus = status;
      state.injectCount = count;
      sendJson(request.response, HttpStatus.ok, {
        'ok': true,
        'status': status,
        'count': count,
      });
      continue;
    }

    if (state.maybeInjectError(request)) {
      continue;
    }

    if (path.startsWith('/google-oauth') ||
        path.startsWith('/ms-login') ||
        path.startsWith('/googleapis/oauth2') ||
        path == '/graph/me') {
      await handleFakeOAuth(request, state);
    } else if (path.startsWith('/googleapis/drive') ||
        path.startsWith('/googleapis/upload/drive')) {
      await handleFakeDrive(request, state);
    } else if (path.startsWith('/graph/me/drive')) {
      await handleFakeOneDrive(request, state);
    } else if (path.startsWith('/googleapis/calendar')) {
      await handleFakeCalendar(request, state);
    } else if (path.startsWith('/googleapis/tasks')) {
      await handleFakeTasks(request, state);
    } else if (path.startsWith('/gmail')) {
      await handleFakeGmail(request, state);
    } else if (path.startsWith('/openai') ||
        path.startsWith('/gemini') ||
        path.startsWith('/anthropic')) {
      await handleFakeLlm(request, state);
    } else {
      sendJson(request.response, HttpStatus.notFound, {
        'error': 'Unknown fake_cloud route: $path',
      });
    }
  }
}
