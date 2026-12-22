import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';
import '../domain/domain.dart';

/// Renders loading, empty, error, or content state consistently using Figma
/// `FLOW B` Aurora Glass Empty Hero, Local LLM Shimmer Skeleton, and Coral Error Banner.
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
      UiStateMode.loading => const _LoadingStateView(),
      UiStateMode.empty => _EmptyStateView(
        title: emptyTitle,
        subtitle: emptySubtitle,
      ),
      UiStateMode.error => _ErrorStateView(
        message: errorMessage,
        onRetry: onRetry,
      ),
    };
  }
}

class _EmptyStateView extends StatelessWidget {
  const _EmptyStateView({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final tday = Theme.of(context).extension<TdayColors>() ?? TdayColors.light;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final onHero = Theme.of(context).brightness == Brightness.dark
        ? tday.authoringHeaderFg
        : cs.onPrimary;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(TdaySpace.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 160,
              height: 160,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Positioned(
                    left: -8,
                    top: -6,
                    child: Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: tday.sky.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                  Positioned(
                    right: -6,
                    bottom: 8,
                    child: Container(
                      width: 112,
                      height: 112,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: tday.lavender.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                  Container(
                    width: 124,
                    height: 124,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLowest.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(TdaySpace.s32),
                      border: Border.all(
                        color: tday.mintGlowBorder.withValues(alpha: 0.85),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: tday.heroGradientStart.withValues(alpha: 0.16),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        gradient: LinearGradient(
                          colors: [
                            tday.heroGradientStart,
                            tday.heroGradientEnd,
                          ],
                        ),
                      ),
                      child: Icon(Icons.auto_awesome, color: onHero, size: 28),
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: TdaySpace.s12,
                        vertical: TdaySpace.s4,
                      ),
                      decoration: BoxDecoration(
                        color: tday.authoringAccentBg,
                        borderRadius: BorderRadius.circular(TdayRadius.full),
                        border: Border.all(color: tday.luminousBorder),
                      ),
                      child: Text(
                        '✦ 첫 기록 준비 완료',
                        style: tt.labelSmall?.copyWith(
                          color: tday.authoringAccentFg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: TdaySpace.s16),
            Text(
              title,
              style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: TdaySpace.s8),
            Text(
              subtitle,
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadingStateView extends StatelessWidget {
  const _LoadingStateView();

  @override
  Widget build(BuildContext context) {
    final tday = Theme.of(context).extension<TdayColors>() ?? TdayColors.light;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(TdaySpace.s16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      tday.sky.withValues(alpha: 0.45),
                      tday.lavender.withValues(alpha: 0.45),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(TdayRadius.xl),
                  border: Border.all(
                    color: tday.mintGlowBorder.withValues(alpha: 0.8),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: cs.primary,
                          ),
                        ),
                        const SizedBox(width: TdaySpace.s8),
                        Expanded(
                          child: Text(
                            '로컬 LLM이 오늘의 기록을 정리 중입니다…',
                            style: tt.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: TdaySpace.s12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(TdayRadius.full),
                      child: LinearProgressIndicator(
                        minHeight: 6,
                        color: tday.heroGradientMid,
                        backgroundColor: cs.surfaceContainerLowest,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: TdaySpace.s12),
              for (var i = 0; i < 2; i++) ...[
                if (i > 0) const SizedBox(height: TdaySpace.s12),
                _SkeletonCard(tday: tday, cs: cs),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard({required this.tday, required this.cs});

  final TdayColors tday;
  final ColorScheme cs;

  @override
  Widget build(BuildContext context) {
    final shimmerGradient = LinearGradient(
      colors: [
        tday.sky.withValues(alpha: 0.45),
        tday.lavender.withValues(alpha: 0.45),
        tday.mint.withValues(alpha: 0.45),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(TdaySpace.s16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(TdayRadius.xl),
        border: Border.all(color: tday.authoringCardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 140,
            height: 16,
            decoration: BoxDecoration(
              gradient: shimmerGradient,
              borderRadius: BorderRadius.circular(TdayRadius.sm),
            ),
          ),
          const SizedBox(height: TdaySpace.s12),
          Container(
            width: double.infinity,
            height: 12,
            decoration: BoxDecoration(
              gradient: shimmerGradient,
              borderRadius: BorderRadius.circular(TdayRadius.sm),
            ),
          ),
          const SizedBox(height: TdaySpace.s8),
          FractionallySizedBox(
            widthFactor: 0.78,
            child: Container(
              height: 12,
              decoration: BoxDecoration(
                gradient: shimmerGradient,
                borderRadius: BorderRadius.circular(TdayRadius.sm),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorStateView extends StatelessWidget {
  const _ErrorStateView({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tday = Theme.of(context).extension<TdayColors>() ?? TdayColors.light;
    final tt = Theme.of(context).textTheme;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s24),
          child: Container(
            padding: const EdgeInsets.all(TdaySpace.s24),
            decoration: BoxDecoration(
              color: tday.destructiveBg.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(TdayRadius.xl),
              border: Border.all(color: tday.destructiveBorder),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline, size: 44, color: tday.destructiveFg),
                const SizedBox(height: TdaySpace.s12),
                Text(
                  message,
                  style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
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
      ),
    );
  }
}
