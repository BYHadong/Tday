import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../core/services/card_statement_models.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;

/// Summary bar showing selected counts, tabular net spend, and import toggles.
class StatementImportSummaryBar extends StatelessWidget {
  const StatementImportSummaryBar({
    super.key,
    required this.totalCount,
    required this.selectedCount,
    required this.netExpenseKrw,
    required this.cancelledCount,
    required this.incomeCount,
    required this.duplicateCount,
    required this.reviewCount,
    required this.excludeDuplicates,
    required this.autoLinkActivities,
    required this.onToggleExcludeDuplicates,
    required this.onToggleAutoLinkActivities,
    required this.onToggleSelectAll,
  });

  final int totalCount;
  final int selectedCount;
  final int netExpenseKrw;
  final int cancelledCount;
  final int incomeCount;
  final int duplicateCount;
  final int reviewCount;
  final bool excludeDuplicates;
  final bool autoLinkActivities;
  final ValueChanged<bool> onToggleExcludeDuplicates;
  final ValueChanged<bool> onToggleAutoLinkActivities;
  final VoidCallback onToggleSelectAll;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final allSelected = totalCount > 0 && selectedCount == totalCount;

    return TdayAuthoringSectionCard(
      icon: Icons.summarize_outlined,
      title: '추출 요약',
      badgeText: '$selectedCount / $totalCount건',
      trailing: TextButton(
        onPressed: totalCount == 0 ? null : onToggleSelectAll,
        child: Text(allSelected ? '전체 해제' : '전체 선택'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: TdaySpace.s12,
            runSpacing: TdaySpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '선택 지출 합계 ${formatKrw(netExpenseKrw)}',
                style: tt.titleSmall?.tabular.copyWith(
                  fontWeight: FontWeight.w800,
                  color: cs.primary,
                ),
              ),
              if (cancelledCount > 0)
                _CountBadge(
                  label: '취소 $cancelledCount건',
                  color: cs.errorContainer,
                  fgColor: cs.onErrorContainer,
                ),
              if (incomeCount > 0)
                _CountBadge(
                  label: '입금 $incomeCount건',
                  color: tday.mint.withValues(alpha: 0.5),
                  fgColor: tday.success,
                ),
              if (duplicateCount > 0)
                _CountBadge(
                  label: '중복 $duplicateCount건',
                  color: cs.surfaceContainerHighest,
                  fgColor: cs.onSurfaceVariant,
                ),
              if (reviewCount > 0)
                _CountBadge(
                  label: '확인 필요 $reviewCount건',
                  color: tday.peach.withValues(alpha: 0.55),
                  fgColor: tday.warning,
                ),
            ],
          ),
          const SizedBox(height: TdaySpace.s8),
          Wrap(
            spacing: TdaySpace.s8,
            runSpacing: TdaySpace.s4,
            children: [
              FilterChip(
                selected: excludeDuplicates,
                label: const Text('중복 자동 제외'),
                onSelected: onToggleExcludeDuplicates,
              ),
              FilterChip(
                selected: autoLinkActivities,
                label: const Text('일과 자동 연결'),
                onSelected: onToggleAutoLinkActivities,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({
    required this.label,
    required this.color,
    required this.fgColor,
  });

  final String label;
  final Color color;
  final Color fgColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s8,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(TdayRadius.full),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.tabular
            .copyWith(color: fgColor, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Collapsible spreadsheet column mapping override controls.
class StatementColumnMappingCard extends StatelessWidget {
  const StatementColumnMappingCard({
    super.key,
    required this.headers,
    required this.mapping,
    required this.onChanged,
  });

  final List<String> headers;
  final StatementColumnMapping mapping;
  final ValueChanged<StatementColumnMapping> onChanged;

  @override
  Widget build(BuildContext context) {
    if (headers.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        leading: const Icon(Icons.view_column_outlined, size: 20),
        title: const Text('컬럼 매핑 조정'),
        subtitle: Text(
          '거래일 · 가맹점 · 금액 열이 다르게 인식되면 직접 변경하세요.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          TdaySpace.s16,
          0,
          TdaySpace.s16,
          TdaySpace.s16,
        ),
        children: [
          Wrap(
            spacing: TdaySpace.s8,
            runSpacing: TdaySpace.s8,
            children: [
              _ColumnDropdown(
                label: '날짜',
                headers: headers,
                value: mapping.dateCol,
                allowNone: false,
                onChanged: (v) => onChanged(mapping.copyWith(dateCol: v)),
              ),
              _ColumnDropdown(
                label: '가맹점',
                headers: headers,
                value: mapping.merchantCol,
                allowNone: false,
                onChanged: (v) => onChanged(mapping.copyWith(merchantCol: v)),
              ),
              _ColumnDropdown(
                label: '금액',
                headers: headers,
                value: mapping.amountCol,
                allowNone: false,
                onChanged: (v) => onChanged(mapping.copyWith(amountCol: v)),
              ),
              _ColumnDropdown(
                label: '카테고리',
                headers: headers,
                value: mapping.categoryCol,
                allowNone: true,
                onChanged: (v) => onChanged(mapping.copyWith(categoryCol: v)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ColumnDropdown extends StatelessWidget {
  const _ColumnDropdown({
    required this.label,
    required this.headers,
    required this.value,
    required this.allowNone,
    required this.onChanged,
  });

  final String label;
  final List<String> headers;
  final int value;
  final bool allowNone;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final safeValue = (value >= 0 && value < headers.length)
        ? value
        : (allowNone ? -1 : 0);
    return SizedBox(
      width: 150,
      child: DropdownButtonFormField<int>(
        isExpanded: true,
        initialValue: safeValue,
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: TdaySpace.s12,
            vertical: TdaySpace.s8,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(TdayRadius.md),
          ),
        ),
        items: [
          if (allowNone)
            const DropdownMenuItem<int>(
              value: -1,
              child: Text('사용 안 함', overflow: TextOverflow.ellipsis),
            ),
          for (var i = 0; i < headers.length; i++)
            DropdownMenuItem<int>(
              value: i,
              child: Text(
                headers[i].trim().isEmpty ? '열 ${i + 1}' : headers[i].trim(),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}

/// Source picker & thumbnail strip for Screenshot OCR import.
class ScreenshotOcrSourceCard extends StatelessWidget {
  const ScreenshotOcrSourceCard({
    super.key,
    required this.isDesktop,
    required this.isProcessing,
    required this.imageBytesList,
    required this.referenceYear,
    required this.overrideYear,
    required this.hasCandidates,
    required this.onPickImages,
    required this.onTakePhoto,
    required this.onPasteClipboard,
    required this.onRemoveImage,
    required this.onOverrideYearChanged,
    required this.onRunAiPolish,
  });

  final bool isDesktop;
  final bool isProcessing;
  final List<Uint8List> imageBytesList;
  final int referenceYear;
  final int? overrideYear;
  final bool hasCandidates;
  final VoidCallback onPickImages;
  final VoidCallback onTakePhoto;
  final VoidCallback onPasteClipboard;
  final ValueChanged<int> onRemoveImage;
  final ValueChanged<int?> onOverrideYearChanged;
  final VoidCallback? onRunAiPolish;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final years = [
      referenceYear - 2,
      referenceYear - 1,
      referenceYear,
      referenceYear + 1,
    ];

    return TdayAuthoringSectionCard(
      icon: Icons.document_scanner_outlined,
      title: '앱 스크린샷 OCR',
      badgeText: '🔒 기기 내 OCR',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isDesktop
                ? '캡처 이미지를 선택하거나 Ctrl+V로 붙여넣으면 기기 내에서 바로 추출합니다.'
                : '갤러리 스크린샷을 여러 장 선택하거나 카메라로 영수증·명세서를 촬영해 추출합니다.',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: TdaySpace.s12),
          Wrap(
            spacing: TdaySpace.s8,
            runSpacing: TdaySpace.s8,
            children: [
              FilledButton.icon(
                key: const ValueKey('stmt_ocr_pick_images_btn'),
                onPressed: isProcessing ? null : onPickImages,
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(isDesktop ? '이미지 파일 선택' : '갤러리 스크린샷 선택'),
              ),
              if (!isDesktop)
                OutlinedButton.icon(
                  onPressed: isProcessing ? null : onTakePhoto,
                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                  label: const Text('카메라 촬영'),
                ),
              OutlinedButton.icon(
                key: const ValueKey('stmt_ocr_paste_btn'),
                onPressed: isProcessing ? null : onPasteClipboard,
                icon: const Icon(Icons.content_paste_rounded, size: 18),
                label: Text(isDesktop ? '클립보드 붙여넣기 (Ctrl+V)' : '클립보드 붙여넣기'),
              ),
            ],
          ),
          const SizedBox(height: TdaySpace.s12),
          Wrap(
            spacing: TdaySpace.s8,
            runSpacing: TdaySpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '기준 연도:',
                style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
              ChoiceChip(
                label: const Text('자동'),
                selected: overrideYear == null,
                onSelected: (_) => onOverrideYearChanged(null),
              ),
              for (final y in years)
                ChoiceChip(
                  label: Text('$y년'),
                  selected: overrideYear == y,
                  onSelected: (_) => onOverrideYearChanged(y),
                ),
              if (hasCandidates && onRunAiPolish != null)
                OutlinedButton.icon(
                  onPressed: isProcessing ? null : onRunAiPolish,
                  icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                  label: const Text('AI 오타·분류 보정'),
                ),
            ],
          ),
          if (isProcessing) ...[
            const SizedBox(height: TdaySpace.s12),
            const LinearProgressIndicator(),
            const SizedBox(height: TdaySpace.s4),
            Text(
              '기기 내에서 텍스트를 인식하고 있습니다...',
              style: tt.bodySmall?.copyWith(color: cs.primary),
            ),
          ],
          if (imageBytesList.isNotEmpty) ...[
            const SizedBox(height: TdaySpace.s12),
            SizedBox(
              height: 82,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: imageBytesList.length,
                separatorBuilder: (_, _) => const SizedBox(width: TdaySpace.s8),
                itemBuilder: (context, idx) => Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(TdayRadius.md),
                      child: Container(
                        width: 68,
                        height: 80,
                        decoration: BoxDecoration(
                          border: Border.all(color: tday.authoringCardBorder),
                          borderRadius: BorderRadius.circular(TdayRadius.md),
                        ),
                        child: Image.memory(
                          imageBytesList[idx],
                          fit: BoxFit.cover,
                          cacheWidth: 160,
                        ),
                      ),
                    ),
                    Positioned(
                      top: 2,
                      right: 2,
                      child: InkWell(
                        onTap: () => onRemoveImage(idx),
                        child: CircleAvatar(
                          radius: 10,
                          backgroundColor: cs.scrim.withValues(alpha: 0.72),
                          child: Icon(
                            Icons.close,
                            size: 12,
                            color: cs.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Editable row card for a single extracted [StatementImportCandidate].
class StatementCandidateRowTile extends StatelessWidget {
  const StatementCandidateRowTile({
    super.key,
    required this.candidate,
    required this.onToggleSelected,
    required this.onCycleKind,
    required this.onEdit,
  });

  final StatementImportCandidate candidate;
  final ValueChanged<bool> onToggleSelected;
  final VoidCallback onCycleKind;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;

    final (amountText, amountColor) = switch (candidate.kind) {
      StatementRowKind.expense => (
        '-${formatKrw(candidate.amountKrw)}',
        cs.onSurface,
      ),
      StatementRowKind.cancelled => (
        '취소 ${formatKrw(candidate.amountKrw)}',
        cs.error,
      ),
      StatementRowKind.income => (
        '+${formatKrw(candidate.amountKrw)}',
        tday.success,
      ),
    };

    final (chipBg, chipFg) = switch (candidate.kind) {
      StatementRowKind.expense => (
        cs.surfaceContainerHighest,
        cs.onSurfaceVariant,
      ),
      StatementRowKind.cancelled => (cs.errorContainer, cs.onErrorContainer),
      StatementRowKind.income => (
        tday.mint.withValues(alpha: 0.55),
        tday.success,
      ),
    };

    final timeLabel = candidate.hasExplicitTime
        ? ' ${candidate.timestampLocal.hour.toString().padLeft(2, '0')}:${candidate.timestampLocal.minute.toString().padLeft(2, '0')}'
        : '';

    return Opacity(
      opacity: candidate.selected ? 1.0 : 0.62,
      child: Container(
        margin: const EdgeInsets.only(bottom: TdaySpace.s8),
        decoration: BoxDecoration(
          color: candidate.needsReview
              ? tday.peach.withValues(alpha: 0.16)
              : cs.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(TdayRadius.md),
          border: Border.all(
            color: candidate.needsReview
                ? tday.warning.withValues(alpha: 0.5)
                : cs.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        child: InkWell(
          onTap: onEdit,
          borderRadius: BorderRadius.circular(TdayRadius.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: TdaySpace.s8,
              vertical: TdaySpace.s8,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: candidate.selected,
                  onChanged: (v) => onToggleSelected(v ?? false),
                  visualDensity: VisualDensity.compact,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              candidate.merchant,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                decoration:
                                    candidate.kind == StatementRowKind.cancelled
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                          ),
                          const SizedBox(width: TdaySpace.s8),
                          Text(
                            amountText,
                            style: tt.titleSmall?.tabular.copyWith(
                              color: amountColor,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: TdaySpace.s8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${candidate.dateKey}$timeLabel',
                            style: tt.bodySmall?.tabular.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          InkWell(
                            onTap: onCycleKind,
                            borderRadius: BorderRadius.circular(
                              TdayRadius.full,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: TdaySpace.s8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: chipBg,
                                borderRadius: BorderRadius.circular(
                                  TdayRadius.full,
                                ),
                              ),
                              child: Text(
                                candidate.kind.label,
                                style: tt.labelSmall?.copyWith(
                                  color: chipFg,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: TdaySpace.s8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: cs.primaryContainer.withValues(
                                alpha: 0.65,
                              ),
                              borderRadius: BorderRadius.circular(
                                TdayRadius.full,
                              ),
                            ),
                            child: Text(
                              candidate.categoryName,
                              style: tt.labelSmall?.copyWith(
                                color: cs.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (candidate.isDuplicate)
                            _CountBadge(
                              label: '중복',
                              color: cs.surfaceContainerHighest,
                              fgColor: cs.onSurfaceVariant,
                            ),
                          if (candidate.needsReview)
                            _CountBadge(
                              label: '확인 필요',
                              color: tday.peach.withValues(alpha: 0.55),
                              fgColor: tday.warning,
                            ),
                        ],
                      ),
                      if (candidate.memo.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          candidate.memo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
