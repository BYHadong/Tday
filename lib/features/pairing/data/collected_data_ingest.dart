import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/platform.dart';

/// Moves notifications and visits queued by the native collector into the
/// store and turns payment notifications into AI-draft [PaymentLog]s that
/// the user reviews.
Future<void> ingestCollectedData(
  TdayStore store,
  CollectorPlatformBridge bridge,
) async {
  final notifications = await bridge.drainQueuedNotifications();
  final visits = await bridge.drainGeofenceVisits();
  store.ingestRawNotifications(
    notifications.map(
      (n) => RawNotificationItem(
        id: n.id,
        packageName: n.packageName,
        title: n.title,
        body: n.text,
        receivedAtUtc: n.postedAtUtc,
      ),
    ),
  );
  store.ingestLocationVisits(
    visits.map(
      (v) => LocationVisit(
        id: v.id,
        placeName: v.label,
        latitude: v.latitude,
        longitude: v.longitude,
        arrivedAtUtc: v.arrivedAtUtc,
        departedAtUtc: v.departedAtUtc,
      ),
    ),
  );
  _draftPaymentsFromNotifications(store);
  store.markAllNotificationsParsed();
  await bridge.clearQueuedNotifications();
}

void _draftPaymentsFromNotifications(TdayStore store) {
  for (final n in store.rawNotifications.where((n) => !n.isParsed)) {
    final extracted = LlmExtractionResult.fallbackFromNotification(
      '${n.title} ${n.body}',
    );
    if (extracted.amountMinor <= 0) continue;
    final categoryId = store.categories
        .firstWhere(
          (c) => c.name == extracted.category,
          orElse: () => store.categories.first,
        )
        .id;
    store.upsertPayment(
      PaymentLog(
        id: 'pay_notif_${n.id}',
        amount: extracted.amountMinor,
        merchant: extracted.merchant,
        categoryId: categoryId,
        timestampUtc: n.receivedAtUtc,
        isCancelled: extracted.isCancellation,
        sourceVersion: SourceVersion.aiDraft,
        lowConfidenceReview: true,
      ),
    );
  }
}
