import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';
import '../domain/domain.dart';

/// Renders loading, empty, error, or content state consistently.
class TdayStateView extends StatelessWidget {
  const TdayStateView({
    super.key,
    required this.mode,
    required this.child,
    this.emptyTitle = '기록이 아직 없습니다',
    this.emptySubtitle = '하단 작성 버튼으로 오늘의 첫 기록을 남겨보세요.',
    this.errorMessage = '데이터를 불러오는 중 문제가 발생했습니다.',
    this.onRetry,
  });

  final UiStateMode mode;
  final Widget child;
  final String emptyTitle;
  final String emptySubtitle;
  final String errorMessage;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return switch (mode) {
      UiStateMode.content => child,
      UiStateMode.loading => const Center(
        child: Padding(
          padding: EdgeInsets.all(TdaySpace.s24),
          child: CircularProgressIndicator(),
        ),
      ),
      UiStateMode.empty => Center(
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.inbox_outlined,
                size: 48,
                color: Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(height: TdaySpace.s12),
              Text(
                emptyTitle,
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: TdaySpace.s8),
              Text(
                emptySubtitle,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
      UiStateMode.error => Center(
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 48,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: TdaySpace.s12),
              Text(
                errorMessage,
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              if (onRetry != null) ...[
                const SizedBox(height: TdaySpace.s16),
                FilledButton(onPressed: onRetry, child: const Text('다시 시도')),
              ],
            ],
          ),
        ),
      ),
    };
  }
}
