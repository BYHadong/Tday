import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/platform/platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SimulatedCollectorBridge', () {
    test('drains queued notifications and clears queue', () async {
      final bridge = SimulatedCollectorBridge(listenerEnabled: true);
      bridge.enqueueNotification(
        CapturedNotification(
          id: 'n1',
          packageName: 'com.kakao.pay',
          title: '결제',
          text: '14,500원',
          postedAtUtc: DateTime.utc(2026, 12, 12, 4, 15),
        ),
      );

      expect(await bridge.isNotificationListenerEnabled(), isTrue);
      final firstDrain = await bridge.drainQueuedNotifications();
      expect(firstDrain, hasLength(1));
      expect(firstDrain.first.id, 'n1');

      final secondDrain = await bridge.drainQueuedNotifications();
      expect(secondDrain, isEmpty);
    });

    test('drains geofence visits and clears queue', () async {
      final bridge = SimulatedCollectorBridge();
      bridge.enqueueVisit(
        GeofenceVisit(
          id: 'v1',
          label: '성수동 카페',
          latitude: 37.5445,
          longitude: 127.0560,
          activityType: 'STILL',
          arrivedAtUtc: DateTime.utc(2026, 12, 12, 4, 10),
        ),
      );

      final visits = await bridge.drainGeofenceVisits();
      expect(visits, hasLength(1));
      expect(visits.first.label, '성수동 카페');
      expect(await bridge.drainGeofenceVisits(), isEmpty);
    });
  });

  group('MethodChannelCollectorBridge', () {
    const channel = MethodChannel(MethodChannelCollectorBridge.channelName);

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'forwards MethodChannel calls for listener status and drain',
      () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              switch (call.method) {
                case 'isNotificationListenerEnabled':
                  return true;
                case 'drainQueuedNotifications':
                  return [
                    {
                      'id': 'n2',
                      'packageName': 'com.toss',
                      'title': '토스',
                      'text': '5,000원',
                      'postedAtMs': 1700000000000,
                    },
                  ];
                default:
                  return null;
              }
            });

        final bridge = MethodChannelCollectorBridge(channel: channel);
        expect(await bridge.isNotificationListenerEnabled(), isTrue);
        final items = await bridge.drainQueuedNotifications();
        expect(items, hasLength(1));
        expect(items.first.packageName, 'com.toss');
      },
    );
  });
}
