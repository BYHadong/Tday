import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';
import '../data/data.dart';
import '../navigation/navigation.dart';
import '../utils/utils.dart';
import 'tday_authoring_card.dart';
import 'tday_sheets.dart';

enum _PaletteScope { all, quick, ai, recent }

/// Opens the Figma `PC · MODAL-CMD` global `Ctrl + K` command palette.
Future<void> showTdayCommandPalette(BuildContext context) {
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (_) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(TdaySpace.s24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 540),
        child: TdayCommandPaletteDialog(),
      ),
    ),
  );
}

/// Global `Ctrl + K` Command Palette (`PC · MODAL-CMD` `102:802`).
class TdayCommandPaletteDialog extends ConsumerStatefulWidget {
  const TdayCommandPaletteDialog({super.key});

  @override
  ConsumerState<TdayCommandPaletteDialog> createState() =>
      _TdayCommandPaletteDialogState();
}

class _TdayCommandPaletteDialogState
    extends ConsumerState<TdayCommandPaletteDialog> {
  final _queryCtrl = TextEditingController();
  _PaletteScope _scope = _PaletteScope.all;

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  void _openQuickCapture(BuildContext context, TdayStore store) {
    Navigator.of(context).pop();
    showTdayAuthoringModal<void>(
      context: context,
      builder: (_) => QuickCaptureSheet(
        onSaveNote: store.addQuickNote,
        onSaveRichNote: store.addQuickNote,
      ),
    );
  }

  void _openExport(BuildContext context) {
    Navigator.of(context).pop();
    context.push(TdayRoute.exportImport);
  }

  void _openSearch(BuildContext context) {
    Navigator.of(context).pop();
    context.go(TdayRoute.search);
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(tdayStoreProvider);
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final onHero = Theme.of(context).brightness == Brightness.dark
        ? tday.authoringHeaderFg
        : cs.onPrimary;
    final q = _queryCtrl.text.trim().toLowerCase();

    final recentPayments = store.payments
        .where((p) => q.isEmpty || p.merchant.toLowerCase().contains(q))
        .take(3)
        .toList();
    final recentBlocks = store.activities
        .where((a) => q.isEmpty || a.title.toLowerCase().contains(q))
        .take(2)
        .toList();

    final showQuick =
        _scope == _PaletteScope.all || _scope == _PaletteScope.quick;
    final showAi = _scope == _PaletteScope.all || _scope == _PaletteScope.ai;
    final showRecent =
        _scope == _PaletteScope.all || _scope == _PaletteScope.recent;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [tday.authoringHeaderBg, tday.authoringBackdrop],
        ),
        borderRadius: BorderRadius.circular(TdaySpace.s24),
        border: Border.all(color: tday.mintGlowBorder, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: cs.shadow.withValues(alpha: 0.18),
            blurRadius: 40,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(TdaySpace.s24),
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  TdaySpace.s24,
                  TdaySpace.s16,
                  TdaySpace.s16,
                  TdaySpace.s12,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [
                            tday.heroGradientStart,
                            tday.heroGradientEnd,
                          ],
                        ),
                      ),
                      child: Icon(Icons.auto_awesome, color: onHero, size: 18),
                    ),
                    const SizedBox(width: TdaySpace.s12),
                    Expanded(
                      child: TextField(
                        controller: _queryCtrl,
                        autofocus: true,
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) => _openSearch(context),
                        decoration: InputDecoration(
                          hintText: '기록 검색, 로컬 AI 질문, 또는 빠른 명령어 입력…',
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          hintStyle: tt.bodyMedium?.copyWith(
                            color: tday.authoringCardMutedFg,
                          ),
                        ),
                      ),
                    ),
                    Tooltip(
                      message: '닫기 (ESC)',
                      child: InkWell(
                        onTap: () => Navigator.of(context).pop(),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: 68,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: tday.escBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: tday.escBorder,
                              width: 1.5,
                            ),
                          ),
                          child: Text(
                            'ESC',
                            style: tt.titleSmall?.copyWith(
                              fontSize: 15,
                              color: tday.escFg,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s24),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _ScopePill(
                        label: '✦ 전체',
                        selected: _scope == _PaletteScope.all,
                        onHero: onHero,
                        onTap: () => setState(() => _scope = _PaletteScope.all),
                      ),
                      const SizedBox(width: TdaySpace.s8),
                      _ScopePill(
                        label: '⚡ 빠른 실행',
                        selected: _scope == _PaletteScope.quick,
                        onHero: onHero,
                        onTap: () =>
                            setState(() => _scope = _PaletteScope.quick),
                      ),
                      const SizedBox(width: TdaySpace.s8),
                      _ScopePill(
                        label: '💬 로컬 AI 질문',
                        selected: _scope == _PaletteScope.ai,
                        onHero: onHero,
                        onTap: () => setState(() => _scope = _PaletteScope.ai),
                      ),
                      const SizedBox(width: TdaySpace.s8),
                      _ScopePill(
                        label: '💳 최근 지출·일과',
                        selected: _scope == _PaletteScope.recent,
                        onHero: onHero,
                        onTap: () =>
                            setState(() => _scope = _PaletteScope.recent),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: TdaySpace.s12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s24,
                    vertical: TdaySpace.s4,
                  ),
                  children: [
                    if (showQuick) ...[
                      _PaletteActionRow(
                        title: '✦ AI 3초 빠른 기록 실행',
                        subtitle: '자연어 한 줄로 일정·지출·루틴 즉시 생성',
                        keycap: 'Ctrl + N',
                        highlighted: true,
                        onTap: () => _openQuickCapture(context, store),
                      ),
                      const SizedBox(height: TdaySpace.s8),
                      _PaletteActionRow(
                        title: '📊 주간 3축 교차 리포트(.md) 즉시 내보내기',
                        subtitle: '통계 · 로컬 마크다운 생성',
                        keycap: 'Ctrl + E',
                        onTap: () => _openExport(context),
                      ),
                      const SizedBox(height: TdaySpace.s8),
                    ],
                    if (showAi) ...[
                      _PaletteActionRow(
                        title: _queryCtrl.text.trim().isEmpty
                            ? '✨ "이번 주 카페 지출과 공부 집중 시간 합계 알려줘"'
                            : '✨ "${_queryCtrl.text.trim()}" 로컬 AI 회고',
                        subtitle: '로컬 LLM 즉시 회고',
                        keycap: '↵ 추론',
                        onTap: () => _openSearch(context),
                      ),
                      const SizedBox(height: TdaySpace.s8),
                    ],
                    if (showRecent) ...[
                      for (final p in recentPayments) ...[
                        _PaletteActionRow(
                          title: '💳 ${p.merchant} · ${formatKrw(-p.amount)}',
                          subtitle:
                              '${formatDateKey(p.timestampUtc.toLocal())} · 가계부 지출',
                          keycap: '이동 →',
                          onTap: () {
                            Navigator.of(context).pop();
                            context.go(TdayRoute.ledger);
                          },
                        ),
                        const SizedBox(height: TdaySpace.s8),
                      ],
                      for (final a in recentBlocks) ...[
                        _PaletteActionRow(
                          title: '🕒 ${a.title}',
                          subtitle:
                              '${formatDurationMinutes(a.durationMinutes)} · 일과 타임라인',
                          keycap: '이동 →',
                          onTap: () {
                            Navigator.of(context).pop();
                            context.go(TdayRoute.timeline);
                          },
                        ),
                        const SizedBox(height: TdaySpace.s8),
                      ],
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s24,
                  vertical: TdaySpace.s12,
                ),
                decoration: BoxDecoration(
                  color: tday.authoringFieldBg,
                  border: Border(
                    top: BorderSide(color: tday.authoringCardBorder),
                  ),
                ),
                child: Wrap(
                  spacing: TdaySpace.s12,
                  runSpacing: TdaySpace.s8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '↑↓ 이동   ↵ 실행   Tab 범위 전환   ESC 닫기',
                      style: tt.labelSmall?.copyWith(
                        color: tday.authoringCardMutedFg,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: tday.shieldBg,
                        borderRadius: BorderRadius.circular(TdayRadius.full),
                        border: Border.all(color: tday.shieldBorder),
                      ),
                      child: Text(
                        '🔒 FTS5 + sqlite-vec 외부 전송 0건',
                        style: tt.labelSmall?.copyWith(
                          color: tday.shieldFg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScopePill extends StatelessWidget {
  const _ScopePill({
    required this.label,
    required this.selected,
    required this.onHero,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color onHero;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.full),
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: selected
              ? LinearGradient(
                  colors: [tday.heroGradientStart, tday.heroGradientEnd],
                )
              : null,
          color: selected ? null : tday.authoringAccentBg,
          borderRadius: BorderRadius.circular(TdayRadius.full),
        ),
        child: Text(
          label,
          style: tt.labelSmall?.copyWith(
            color: selected ? onHero : tday.authoringCardMutedFg,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _PaletteActionRow extends StatelessWidget {
  const _PaletteActionRow({
    required this.title,
    required this.subtitle,
    required this.keycap,
    this.highlighted = false,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String keycap;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: TdaySpace.s16,
          vertical: TdaySpace.s12,
        ),
        decoration: BoxDecoration(
          gradient: highlighted
              ? LinearGradient(
                  colors: [
                    tday.sky.withValues(alpha: 0.45),
                    tday.lavender.withValues(alpha: 0.45),
                  ],
                )
              : null,
          color: highlighted ? null : tday.authoringCardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: highlighted ? tday.luminousBorder : tday.authoringCardBorder,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.labelLarge?.copyWith(
                      color: tday.authoringCardFg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.labelSmall?.copyWith(
                      color: tday.authoringCardMutedFg,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: TdaySpace.s8),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: TdaySpace.s8,
                vertical: TdaySpace.s4,
              ),
              decoration: BoxDecoration(
                color: tday.authoringCardBg,
                borderRadius: BorderRadius.circular(TdayRadius.md),
                border: Border.all(color: tday.authoringCardBorder),
              ),
              child: Text(
                keycap,
                style: tt.labelSmall?.tabular.copyWith(
                  color: tday.authoringAccentFg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
