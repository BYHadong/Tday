import 'package:material_ui/material_ui.dart';

import '../core/data/data.dart';
import '../core/domain/domain.dart';
import '../core/widgets/widgets.dart';
import '../theme/tday_theme.dart';
import 'tday_router.dart';

/// Temporary placeholder screen for Wave 2 screens (`SCR-001`..`SCR-012`).
class TdayPlaceholderScreen extends StatelessWidget {
  const TdayPlaceholderScreen({
    super.key,
    required this.screenId,
    required this.title,
    required this.routePath,
    required this.store,
  });

  final String screenId;
  final String title;
  final String routePath;
  final TdayStore store;

  @override
  Widget build(BuildContext context) {
    return TdayStateView(
      mode: store.uiStateMode,
      onRetry: () => store.setUiStateMode(
        store.uiStateMode == UiStateMode.error
            ? store.uiStateMode
            : store.uiStateMode,
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(TdaySpace.s24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$screenId · $title',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: TdaySpace.s8),
                  Text(
                    '경로: $routePath · 활동 ${store.activities.length}건 · 지출 ${store.payments.length}건',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Maps [routePath] to its Wave 2 placeholder screen.
Widget buildPlaceholderForRoute(String routePath, TdayStore store) {
  final meta = switch (routePath) {
    TdayRoute.onboarding => ('SCR-001', '온보딩'),
    TdayRoute.pairing => ('SCR-002', '기기 페어링'),
    TdayRoute.home => ('SCR-003', '홈'),
    TdayRoute.timeline => ('SCR-004', '타임라인'),
    TdayRoute.ledger => ('SCR-005', '가계부'),
    TdayRoute.calendar => ('SCR-006', '캘린더'),
    TdayRoute.stats => ('SCR-007', '통계 · 인사이트'),
    TdayRoute.search => ('SCR-008', 'AI 검색'),
    TdayRoute.exportImport => ('SCR-009', '내보내기 · 가져오기'),
    TdayRoute.settings => ('SCR-010', '설정'),
    TdayRoute.categories => ('SCR-011', '카테고리 관리'),
    TdayRoute.llm => ('SCR-012', 'AI 모델 설정'),
    _ => ('SCR-003', '홈'),
  };
  return TdayPlaceholderScreen(
    screenId: meta.$1,
    title: meta.$2,
    routePath: routePath,
    store: store,
  );
}
