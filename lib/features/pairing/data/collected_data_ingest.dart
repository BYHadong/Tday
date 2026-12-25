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
  final prefs = await bridge.getNotificationFilterPrefs();

  final financialNotifications = <CapturedNotification>[];
  for (final n in notifications) {
    final parsed = PaymentNotificationParser.parse(
      packageName: n.packageName,
      title: n.title,
      text: n.text,
      prefs: prefs,
    );
    if (parsed != null) {
      financialNotifications.add(n);
    }
  }

  store.ingestRawNotifications(
    financialNotifications.map(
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
  _draftPaymentsFromNotifications(store, prefs);
  store.markAllNotificationsParsed();
  await bridge.clearQueuedNotifications();

  final rawVoiceChunks = await bridge.listVoiceChunks();
  for (final raw in rawVoiceChunks) {
    final incoming = VoiceCaptureChunk.fromJson(raw);
    if (incoming.id.isEmpty) continue;
    final existing = store.allVoiceChunks
        .where((c) => c.id == incoming.id)
        .firstOrNull;
    if (existing != null && existing.isTranscribed && !incoming.isTranscribed) {
      store.upsertVoiceChunk(
        incoming.copyWith(
          transcribedAtUtc: existing.transcribedAtUtc,
          syncState: existing.isDeleted
              ? VoiceSyncState.revoked
              : VoiceSyncState.transcribed,
          isDeleted: existing.isDeleted,
        ),
      );
    } else {
      store.upsertVoiceChunk(incoming);
    }
  }
}

void _draftPaymentsFromNotifications(
  TdayStore store,
  NotificationCollectionPrefs prefs,
) {
  const dedupWindow = Duration(minutes: 3);

  for (final n in store.rawNotifications.where((n) => !n.isParsed)) {
    final parsed = PaymentNotificationParser.parse(
      packageName: n.packageName,
      title: n.title,
      text: n.body,
      prefs: prefs,
    );
    if (parsed == null || parsed.amount <= 0) continue;

    if (parsed.isCancellation) {
      final matched = _findMatchingPaymentForCancellation(
        store.payments,
        amount: parsed.amount,
        merchant: parsed.merchant,
        timestampUtc: n.receivedAtUtc,
      );
      if (matched != null) {
        store.upsertPayment(
          matched.copyWith(
            isCancelled: true,
            updatedAtUtc: DateTime.now().toUtc(),
          ),
        );
        continue;
      }
    }

    // Stage 4: 3-minute cross-app dedup (e.g. Samsung Pay + Card app + Toss).
    final hasDuplicate = store.payments.any(
      (p) =>
          !p.isDeleted &&
          p.amount == parsed.amount &&
          p.isIncome == parsed.isIncome &&
          p.isCancelled == parsed.isCancellation &&
          p.timestampUtc.difference(n.receivedAtUtc).abs() <= dedupWindow,
    );
    if (hasDuplicate) continue;

    final matchedSub = (!parsed.isIncome && !parsed.isCancellation)
        ? PaymentNotificationParser.matchSubscription(
            merchant: parsed.merchant,
            amount: parsed.amount,
            timestampUtc: n.receivedAtUtc,
            subscriptions: store.subscriptions,
          )
        : null;
    final categoryId =
        matchedSub?.categoryId ??
        store.categories
            .firstWhere(
              (c) => c.name == parsed.category,
              orElse: () => store.categories.first,
            )
            .id;
    final memoParts = <String>[
      if (parsed.sourceLabel.isNotEmpty) '${parsed.sourceLabel} 자동수집',
      if (matchedSub != null) '구독 자동매칭: ${matchedSub.name}',
    ];
    store.upsertPayment(
      PaymentLog(
        id: 'pay_notif_${n.id}',
        amount: parsed.amount,
        merchant: parsed.merchant,
        categoryId: categoryId,
        subscriptionId: matchedSub?.id,
        timestampUtc: n.receivedAtUtc,
        isCancelled: parsed.isCancellation,
        isIncome: parsed.isIncome,
        memo: memoParts.join(' · '),
        sourceVersion: SourceVersion.aiDraft,
        lowConfidenceReview: parsed.needsUserReview,
      ),
    );
  }
}

PaymentLog? _findMatchingPaymentForCancellation(
  List<PaymentLog> payments, {
  required int amount,
  required String merchant,
  required DateTime timestampUtc,
}) {
  final lowerMerchant = merchant.toLowerCase();
  for (final p in payments.reversed) {
    if (p.isDeleted || p.isCancelled || p.isIncome) continue;
    if (p.amount != amount) continue;
    if (timestampUtc.difference(p.timestampUtc).abs() >
        const Duration(hours: 24)) {
      continue;
    }
    if (lowerMerchant.isEmpty ||
        p.merchant.toLowerCase().contains(lowerMerchant) ||
        lowerMerchant.contains(p.merchant.toLowerCase())) {
      return p;
    }
  }
  return null;
}
