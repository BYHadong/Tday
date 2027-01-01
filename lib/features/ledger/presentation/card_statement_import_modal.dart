import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pasteboard/pasteboard.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/llm_router.dart';
import '../../../core/platform/platform.dart';
import '../../../core/services/card_statement_models.dart';
import '../../../core/services/card_statement_ocr_parser.dart';
import '../../../core/services/card_statement_parser.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;
import 'card_statement_import_widgets.dart';

/// Initial source tab when opening [CardStatementImportModal].
enum StatementImportSourceMode {
  spreadsheet('엑셀 · CSV'),
  screenshotOcr('스크린샷 OCR'),
  pastedText('텍스트 붙여넣기');

  const StatementImportSourceMode(this.label);
  final String label;
}

/// Summary returned after committing imported card/statement transactions.
class StatementImportCommitResult {
  const StatementImportCommitResult({
    required this.importedCount,
    required this.createdIds,
    required this.primaryMonthLocal,
  });

  final int importedCount;
  final List<String> createdIds;
  final DateTime primaryMonthLocal;
}

/// Opens the unified on-device card statement & screenshot OCR import modal.
Future<StatementImportCommitResult?> showCardStatementImportModal(
  BuildContext context, {
  StatementImportSourceMode initialMode = StatementImportSourceMode.spreadsheet,
  Clock clock = defaultClock,
  StatementOcrService? ocrService,
  Future<PickedPlatformFile?> Function()? onPickSpreadsheetFile,
  Future<List<Uint8List>> Function()? onPickOcrImages,
}) {
  return showTdayAuthoringModal<StatementImportCommitResult>(
    context: context,
    builder: (_) => CardStatementImportModal(
      initialMode: initialMode,
      clock: clock,
      ocrService: ocrService,
      onPickSpreadsheetFile: onPickSpreadsheetFile,
      onPickOcrImages: onPickOcrImages,
    ),
  );
}

/// Unified modal for importing Korean card/bank Excel, CSV, TSV, SMS text,
/// and app screenshots via 100% on-device OCR.
class CardStatementImportModal extends ConsumerStatefulWidget {
  const CardStatementImportModal({
    super.key,
    this.initialMode = StatementImportSourceMode.spreadsheet,
    this.clock = defaultClock,
    this.ocrService,
    this.onPickSpreadsheetFile,
    this.onPickOcrImages,
  });

  final StatementImportSourceMode initialMode;
  final Clock clock;
  final StatementOcrService? ocrService;
  final Future<PickedPlatformFile?> Function()? onPickSpreadsheetFile;
  final Future<List<Uint8List>> Function()? onPickOcrImages;

  @override
  ConsumerState<CardStatementImportModal> createState() =>
      _CardStatementImportModalState();
}

class _CardStatementImportModalState
    extends ConsumerState<CardStatementImportModal> {
  static const int _initialVisibleLimit = 40;
  static const int _pageStep = 40;

  late StatementImportSourceMode _mode = widget.initialMode;
  final _pasteController = TextEditingController();
  final _fileService = createPlatformFileService();
  final _focusNode = FocusNode();

  String? _loadedFileName;
  Map<String, List<List<String>>> _workbookSheets = const {};
  String? _selectedSheetName;
  List<List<String>> _rawTableRows = const [];
  StatementColumnMapping? _columnMapping;
  List<Uint8List> _ocrImages = const [];
  List<OcrDocumentResult> _ocrDocuments = const [];
  int? _overrideYear;

  List<StatementImportCandidate> _candidates = const [];
  bool _excludeDuplicates = true;
  bool _autoLinkActivities = true;
  bool _isProcessing = false;
  String? _errorMessage;
  int _visibleLimit = _initialVisibleLimit;

  StatementOcrService get _ocrService =>
      widget.ocrService ?? ref.read(statementOcrServiceProvider);

  TdayStore get _store => ref.read(tdayStoreProvider);

  bool get _isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux);

  @override
  void dispose() {
    _pasteController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  List<String> get _currentHeaders {
    if (_rawTableRows.isEmpty || _columnMapping == null) return const [];
    final idx = _columnMapping!.headerRowIndex;
    if (idx < 0 || idx >= _rawTableRows.length) return const [];
    return _rawTableRows[idx];
  }

  Future<void> _pickSpreadsheet() async {
    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });
    try {
      final picked = widget.onPickSpreadsheetFile != null
          ? await widget.onPickSpreadsheetFile!()
          : await _fileService.pickFile(
              allowedExtensions: const ['xlsx', 'xls', 'csv', 'tsv'],
            );
      if (picked == null || !mounted) {
        if (mounted) setState(() => _isProcessing = false);
        return;
      }

      final isZip =
          picked.bytes.length >= 2 &&
          picked.bytes[0] == 0x50 &&
          picked.bytes[1] == 0x4B;
      final isOle2 =
          picked.bytes.length >= 4 &&
          picked.bytes[0] == 0xD0 &&
          picked.bytes[1] == 0xCF &&
          picked.bytes[2] == 0x11 &&
          picked.bytes[3] == 0xE0;
      if (isOle2) {
        throw const UnsupportedBinaryXlsException();
      }

      String? decodedText;
      if (!isZip) {
        try {
          decodedText = utf8.decode(picked.bytes);
        } on FormatException {
          decodedText = await _ocrService.decodeTextBytes(picked.bytes);
        }
      }
      final workbook = parseSpreadsheetAuto(
        picked.bytes,
        decodedText: decodedText,
      );
      if (workbook.sheets.isEmpty) {
        setState(() {
          _isProcessing = false;
          _errorMessage = '파일에서 시트 데이터를 찾지 못했습니다.';
        });
        return;
      }
      final firstSheetEntry = workbook.sheets.entries.first;
      final firstSheet = firstSheetEntry.value;
      final mapping = CardStatementParser.detectColumns(firstSheet);
      final parsed = CardStatementParser.parseTableRows(
        firstSheet,
        mapping: mapping,
        existingPayments: _store.payments,
        referenceDateLocal: widget.clock().toLocal(),
      );

      if (!mounted) return;
      setState(() {
        _loadedFileName = picked.name;
        _workbookSheets = workbook.sheets;
        _selectedSheetName = firstSheetEntry.key;
        _rawTableRows = firstSheet;
        _columnMapping = mapping;
        _candidates = _applyDuplicateSelection(parsed);
        _visibleLimit = _initialVisibleLimit;
        _isProcessing = false;
        if (parsed.isEmpty) {
          _errorMessage = '인식된 거래 행이 없습니다. 컬럼 매핑을 확인해 주세요.';
        }
      });
    } on UnsupportedBinaryXlsException catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _errorMessage = '파일을 읽는 중 오류가 발생했습니다. .xlsx 또는 .csv 파일인지 확인해 주세요.';
      });
    }
  }

  void _selectSheet(String sheetName) {
    final rows = _workbookSheets[sheetName];
    if (rows == null) return;
    final mapping = CardStatementParser.detectColumns(rows);
    final parsed = CardStatementParser.parseTableRows(
      rows,
      mapping: mapping,
      existingPayments: _store.payments,
      referenceDateLocal: widget.clock().toLocal(),
    );
    setState(() {
      _selectedSheetName = sheetName;
      _rawTableRows = rows;
      _columnMapping = mapping;
      _candidates = _applyDuplicateSelection(parsed);
      _visibleLimit = _initialVisibleLimit;
      _errorMessage = parsed.isEmpty ? '선택한 시트에서 인식된 거래 행이 없습니다.' : null;
    });
  }

  void _updateColumnMapping(StatementColumnMapping next) {
    final parsed = CardStatementParser.parseTableRows(
      _rawTableRows,
      mapping: next,
      existingPayments: _store.payments,
      referenceDateLocal: widget.clock().toLocal(),
    );
    setState(() {
      _columnMapping = next;
      _candidates = _applyDuplicateSelection(parsed);
      _errorMessage = parsed.isEmpty ? '선택한 컬럼으로 인식된 거래 행이 없습니다.' : null;
    });
  }

  Future<void> _pickOcrImagesFromSource() async {
    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });
    try {
      final newBytes = <Uint8List>[];
      if (widget.onPickOcrImages != null) {
        newBytes.addAll(await widget.onPickOcrImages!());
      } else if (_isDesktop) {
        final files = await externalActivity.run(
          () => FilePicker.pickFiles(type: FileType.image),
        );
        for (final f in files) {
          if (f.path != null && f.path!.isNotEmpty) {
            final data = await File(f.path!).readAsBytes();
            if (data.isNotEmpty) newBytes.add(data);
          }
        }
      } else {
        final picked = await externalActivity.run(
          () => ImagePicker().pickMultiImage(),
        );
        for (final x in picked) {
          final data = await x.readAsBytes();
          if (data.isNotEmpty) newBytes.add(data);
        }
      }

      if (!mounted) return;
      if (newBytes.isEmpty) {
        setState(() => _isProcessing = false);
        return;
      }
      await _appendAndRecognizeImages(newBytes);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _errorMessage = '이미지를 불러오지 못했습니다.';
      });
    }
  }

  Future<void> _takeOcrPhoto() async {
    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });
    try {
      final picked = await externalActivity.run(
        () => ImagePicker().pickImage(source: ImageSource.camera),
      );
      if (picked == null || !mounted) {
        if (mounted) setState(() => _isProcessing = false);
        return;
      }
      final bytes = await picked.readAsBytes();
      await _appendAndRecognizeImages([bytes]);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _errorMessage = '카메라 촬영에 실패했습니다.';
      });
    }
  }

  Future<void> _pasteClipboardImage() async {
    try {
      Uint8List? bytes;
      try {
        bytes = await Pasteboard.image;
        if (bytes == null || bytes.isEmpty) {
          final files = await Pasteboard.files();
          for (final p in files) {
            final lower = p.toLowerCase();
            if (lower.endsWith('.png') ||
                lower.endsWith('.jpg') ||
                lower.endsWith('.jpeg') ||
                lower.endsWith('.webp')) {
              final f = File(p);
              if (f.existsSync()) {
                bytes = await f.readAsBytes();
                break;
              }
            }
          }
        }
      } catch (_) {
        // Fallback to Android MethodChannel clipboard image.
      }

      if ((bytes == null || bytes.isEmpty) &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android) {
        bytes = await const MethodChannel('com.byhadong.tday/storage')
            .invokeMethod<Uint8List>('readClipboardImage');
      }

      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        showTdaySnackBar(context, message: '클립보드에 이미지가 없습니다.');
        return;
      }
      if (_mode != StatementImportSourceMode.screenshotOcr) {
        setState(() => _mode = StatementImportSourceMode.screenshotOcr);
      }
      await _appendAndRecognizeImages([bytes]);
    } catch (_) {
      if (!mounted) return;
      showTdaySnackBar(context, message: '클립보드 이미지를 읽지 못했습니다.');
    }
  }

  Future<void> _appendAndRecognizeImages(List<Uint8List> addedImages) async {
    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });
    final nextImages = [..._ocrImages, ...addedImages];
    final nextDocs = [..._ocrDocuments];
    try {
      for (final bytes in addedImages) {
        final doc = await _ocrService.recognizeImage(bytes);
        nextDocs.add(doc);
      }
      final parsed = CardStatementOcrParser.parseDocuments(
        nextDocs,
        referenceDateLocal: widget.clock().toLocal(),
        overrideYear: _overrideYear,
        existingPayments: _store.payments,
      );
      if (!mounted) return;
      setState(() {
        _ocrImages = nextImages;
        _ocrDocuments = nextDocs;
        _candidates = _applyDuplicateSelection(parsed);
        _visibleLimit = _initialVisibleLimit;
        _isProcessing = false;
        if (parsed.isEmpty) {
          _errorMessage = '스크린샷에서 금액 내역을 찾지 못했습니다. 해상도가 선명한 화면을 선택해 주세요.';
        }
      });
    } on StatementOcrException catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _errorMessage = '이미지 OCR 처리 중 오류가 발생했습니다.';
      });
    }
  }

  void _removeOcrImage(int idx) {
    final nextImages = [..._ocrImages]..removeAt(idx);
    final nextDocs = [..._ocrDocuments]..removeAt(idx);
    final parsed = CardStatementOcrParser.parseDocuments(
      nextDocs,
      referenceDateLocal: widget.clock().toLocal(),
      overrideYear: _overrideYear,
      existingPayments: _store.payments,
    );
    setState(() {
      _ocrImages = nextImages;
      _ocrDocuments = nextDocs;
      _candidates = _applyDuplicateSelection(parsed);
      _errorMessage = null;
    });
  }

  void _changeOverrideYear(int? year) {
    final parsed = CardStatementOcrParser.parseDocuments(
      _ocrDocuments,
      referenceDateLocal: widget.clock().toLocal(),
      overrideYear: year,
      existingPayments: _store.payments,
    );
    setState(() {
      _overrideYear = year;
      _candidates = _applyDuplicateSelection(parsed);
    });
  }

  Future<void> _runAiPolish() async {
    if (_candidates.isEmpty) return;
    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });
    try {
      final router = ref.read(llmRouterProvider);
      final compact = [
        for (var i = 0; i < _candidates.length; i++)
          {
            'i': i,
            'm': _candidates[i].merchant,
            'a': _candidates[i].amountKrw,
            'c': _candidates[i].categoryName,
          },
      ];
      final res = await router.generateText(
        systemPrompt:
            '당신은 한국어 카드 명세서 OCR 오타 보정기입니다. '
            '입력 JSON 배열의 가맹점명 오타(예: 쿠망->쿠팡, 인旻->민족)와 '
            '카테고리(카페, 식비, 교통, 구독, 쇼핑, 문화·여가, 의료·건강, 기타)만 보정해 '
            '동일한 키 [{"i":0,"m":"...","c":"..."}] JSON 배열만 반환하세요.',
        userPrompt: jsonEncode(compact),
        heuristicFallback: () => jsonEncode(compact),
        formatJson: true,
        temperature: 0.1,
        maxTokens: 1024,
      );
      if (!mounted) return;
      final cleaned = res.text
          .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
          .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
          .trim();
      final decoded = jsonDecode(cleaned);
      if (decoded is List) {
        final next = [..._candidates];
        for (final item in decoded) {
          if (item is! Map) continue;
          final idx = (item['i'] as num?)?.toInt();
          if (idx == null || idx < 0 || idx >= next.length) continue;
          final m = (item['m'] as String?)?.trim();
          final c = (item['c'] as String?)?.trim();
          next[idx] = next[idx].copyWith(
            merchant: (m != null && m.isNotEmpty) ? m : next[idx].merchant,
            categoryName: (c != null && c.isNotEmpty)
                ? c
                : next[idx].categoryName,
          );
        }
        setState(() {
          _candidates = next;
          _isProcessing = false;
        });
        showTdaySnackBar(context, message: '${res.engineLabel} 보정을 적용했습니다.');
        return;
      }
      setState(() => _isProcessing = false);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      showTdaySnackBar(context, message: 'AI 보정 결과를 해석하지 못했습니다.');
    }
  }

  void _parsePastedText() {
    final parsed = CardStatementParser.parsePastedStatementOrMessages(
      _pasteController.text,
      existingPayments: _store.payments,
      referenceDateLocal: widget.clock().toLocal(),
    );
    setState(() {
      _candidates = _applyDuplicateSelection(parsed);
      _visibleLimit = _initialVisibleLimit;
      _errorMessage = parsed.isEmpty ? '추출된 금액 내역이 없습니다. 형식을 확인해 주세요.' : null;
    });
  }

  List<StatementImportCandidate> _applyDuplicateSelection(
    List<StatementImportCandidate> list,
  ) => [
    for (final c in list)
      c.copyWith(selected: _excludeDuplicates ? !c.isDuplicate : true),
  ];

  void _toggleExcludeDuplicates(bool value) {
    setState(() {
      _excludeDuplicates = value;
      _candidates = [
        for (final c in _candidates)
          if (c.isDuplicate) c.copyWith(selected: !value) else c,
      ];
    });
  }

  void _toggleSelectAll() {
    final allSelected =
        _candidates.isNotEmpty && _candidates.every((c) => c.selected);
    setState(() {
      _candidates = [
        for (final c in _candidates) c.copyWith(selected: !allSelected),
      ];
    });
  }

  void _cycleKind(int idx) {
    final current = _candidates[idx];
    final nextKind = switch (current.kind) {
      StatementRowKind.expense => StatementRowKind.cancelled,
      StatementRowKind.cancelled => StatementRowKind.income,
      StatementRowKind.income => StatementRowKind.expense,
    };
    final next = [..._candidates];
    next[idx] = current.copyWith(kind: nextKind);
    setState(() => _candidates = next);
  }

  Future<void> _editCandidate(int idx) async {
    final item = _candidates[idx];
    final merchantCtrl = TextEditingController(text: item.merchant);
    final amountCtrl = TextEditingController(text: item.amountKrw.toString());
    final memoCtrl = TextEditingController(text: item.memo);
    var selectedDate = item.timestampLocal;
    var selectedCategory = item.categoryName;
    var selectedKind = item.kind;
    var applyCategoryToSameMerchant = false;

    final catNames = <String>{
      for (final c in _store.categories)
        if (c.type == CategoryType.expense || c.type == CategoryType.both)
          c.name,
      selectedCategory,
    }.toList();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('내역 편집'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: merchantCtrl,
                  decoration: const InputDecoration(labelText: '가맹점 / 내용'),
                ),
                const SizedBox(height: TdaySpace.s8),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: '금액',
                    suffixText: '원',
                  ),
                ),
                const SizedBox(height: TdaySpace.s8),
                TdayDatePickerField(
                  label: '날짜',
                  date: selectedDate,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2035),
                  onChanged: (d) => setDialogState(
                    () => selectedDate = DateTime(
                      d.year,
                      d.month,
                      d.day,
                      selectedDate.hour,
                      selectedDate.minute,
                    ),
                  ),
                ),
                const SizedBox(height: TdaySpace.s8),
                DropdownButtonFormField<StatementRowKind>(
                  initialValue: selectedKind,
                  decoration: const InputDecoration(labelText: '구분'),
                  items: [
                    for (final k in StatementRowKind.values)
                      DropdownMenuItem(value: k, child: Text(k.label)),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => selectedKind = v);
                  },
                ),
                const SizedBox(height: TdaySpace.s8),
                DropdownButtonFormField<String>(
                  initialValue: selectedCategory,
                  decoration: const InputDecoration(labelText: '카테고리'),
                  items: [
                    for (final name in catNames)
                      DropdownMenuItem(value: name, child: Text(name)),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => selectedCategory = v);
                  },
                ),
                CheckboxListTile(
                  value: applyCategoryToSameMerchant,
                  onChanged: (v) => setDialogState(
                    () => applyCategoryToSameMerchant = v ?? false,
                  ),
                  title: const Text('같은 가맹점 전체에 카테고리 적용'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                ),
                TextField(
                  controller: memoCtrl,
                  decoration: const InputDecoration(labelText: '메모'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('적용'),
            ),
          ],
        ),
      ),
    );

    final newMerchant = merchantCtrl.text.trim();
    final newAmount = int.tryParse(amountCtrl.text.trim()) ?? item.amountKrw;
    final newMemo = memoCtrl.text.trim();
    merchantCtrl.dispose();
    amountCtrl.dispose();
    memoCtrl.dispose();

    if (saved != true || !mounted) return;
    final next = [..._candidates];
    next[idx] = item.copyWith(
      merchant: newMerchant.isEmpty ? item.merchant : newMerchant,
      amountKrw: newAmount > 0 ? newAmount : item.amountKrw,
      timestampLocal: selectedDate,
      kind: selectedKind,
      categoryName: selectedCategory,
      memo: newMemo,
      needsReview: false,
      categoryIsExplicit: true,
    );
    if (applyCategoryToSameMerchant) {
      final targetKey = item.merchant.trim().toLowerCase();
      for (var i = 0; i < next.length; i++) {
        if (i != idx && next[i].merchant.trim().toLowerCase() == targetKey) {
          next[i] = next[i].copyWith(
            categoryName: selectedCategory,
            categoryIsExplicit: true,
          );
        }
      }
    }
    setState(() => _candidates = next);
  }

  String _resolveCategoryId(StatementImportCandidate c) {
    final trimmed = c.categoryName.trim();
    if (trimmed.isNotEmpty) {
      final match = _store.categories
          .where((cat) => cat.name == trimmed)
          .firstOrNull;
      if (match != null) {
        if (match.type == CategoryType.time) {
          _store.upsertCategory(match.copyWith(type: CategoryType.both));
        }
        return match.id;
      }
      if (c.categoryIsExplicit) {
        final newId =
            'cat_imp_${widget.clock().millisecondsSinceEpoch}_${_store.categories.length}';
        _store.upsertCategory(
          Category(
            id: newId,
            name: trimmed,
            type: CategoryType.expense,
            tone: TdayTone.values.first,
            iconName: 'receipt_long',
          ),
        );
        return newId;
      }
    }
    final etc = _store.categories
        .where((cat) => cat.id == 'cat_etc')
        .firstOrNull;
    if (etc != null) return etc.id;
    return _store.categories.first.id;
  }

  void _commitImport() {
    final selected = _candidates.where((c) => c.selected).toList();
    if (selected.isEmpty) {
      setState(() => _errorMessage = '가져올 항목을 하나 이상 선택해 주세요.');
      return;
    }

    final stamp = widget.clock().microsecondsSinceEpoch;
    final payments = <PaymentLog>[];
    final monthCounts = <String, int>{};

    for (var i = 0; i < selected.length; i++) {
      final c = selected[i];
      final key = '${c.timestampLocal.year}-${c.timestampLocal.month}';
      monthCounts[key] = (monthCounts[key] ?? 0) + 1;
      payments.add(
        PaymentLog(
          id: 'stmt_${stamp}_$i',
          timestampUtc: c.timestampLocal.toUtc(),
          amount: c.amountKrw,
          merchant: c.merchant,
          categoryId: _resolveCategoryId(c),
          isCancelled: c.kind == StatementRowKind.cancelled,
          isIncome: c.kind == StatementRowKind.income,
          lowConfidenceReview: c.needsReview,
          memo: c.memo,
          sourceVersion: SourceVersion.imported,
        ),
      );
    }

    final createdIds = _store.importPaymentsBatch(
      payments,
      autoLinkActivities: _autoLinkActivities,
    );

    final topMonthKey =
        (monthCounts.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value)))
            .first
            .key;
    final parts = topMonthKey.split('-');
    final primaryMonth = DateTime(int.parse(parts[0]), int.parse(parts[1]), 1);

    Navigator.of(context).pop(
      StatementImportCommitResult(
        importedCount: selected.length,
        createdIds: createdIds,
        primaryMonthLocal: primaryMonth,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedList = _candidates.where((c) => c.selected).toList();
    final netExpense = selectedList
        .where((c) => c.kind == StatementRowKind.expense)
        .fold<int>(0, (sum, c) => sum + c.amountKrw);
    final cancelledCount = selectedList
        .where((c) => c.kind == StatementRowKind.cancelled)
        .length;
    final incomeCount = selectedList
        .where((c) => c.kind == StatementRowKind.income)
        .length;
    final duplicateCount = _candidates.where((c) => c.isDuplicate).length;
    final reviewCount = _candidates.where((c) => c.needsReview).length;
    final visibleCount = _candidates.length < _visibleLimit
        ? _candidates.length
        : _visibleLimit;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyV, control: true):
            _pasteClipboardImage,
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true):
            _pasteClipboardImage,
      },
      child: Focus(
        focusNode: _focusNode,
        child: TdayAuthoringShell(
          heroIcon: Icons.document_scanner_outlined,
          title: '카드 · 금액 내역 가져오기',
          subtitle: '카드사 엑셀(.xlsx/.xls/.csv) 또는 앱 스크린샷(OCR)에서 내역을 추출합니다',
          cancelLabel: '닫기',
          submitLabel: selectedList.isEmpty
              ? '가져오기'
              : '${selectedList.length}건 가져오기',
          onSubmit: selectedList.isEmpty || _isProcessing
              ? null
              : _commitImport,
          children: [
            TdayPillTabBar<StatementImportSourceMode>(
              compact: true,
              items: [
                for (final m in StatementImportSourceMode.values)
                  TdayPillTabItem(value: m, label: m.label),
              ],
              selected: _mode,
              onChanged: (next) => setState(() {
                _mode = next;
                _errorMessage = null;
              }),
            ),
            if (_mode == StatementImportSourceMode.spreadsheet)
              TdayAuthoringSectionCard(
                icon: Icons.table_chart_outlined,
                title: '카드 · 은행 엑셀 / CSV',
                badgeText: _loadedFileName,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '신한·국민·현대·삼성·우리·하나·농협 등의 .xlsx, HTML/XML .xls, CSV/TSV (UTF-8·CP949) 파일을 기기 내에서 바로 읽습니다.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: TdaySpace.s12),
                    Wrap(
                      spacing: TdaySpace.s8,
                      runSpacing: TdaySpace.s8,
                      children: [
                        FilledButton.icon(
                          key: const ValueKey('stmt_pick_spreadsheet_btn'),
                          onPressed: _isProcessing ? null : _pickSpreadsheet,
                          icon: const Icon(
                            Icons.upload_file_outlined,
                            size: 18,
                          ),
                          label: const Text('엑셀 / CSV 파일 선택'),
                        ),
                      ],
                    ),
                    if (_workbookSheets.length > 1) ...[
                      const SizedBox(height: TdaySpace.s12),
                      DropdownButtonFormField<String>(
                        key: const ValueKey('stmt_sheet_selector'),
                        isExpanded: true,
                        initialValue: _selectedSheetName,
                        decoration: TdayAuthoringInputDecoration.of(
                          context,
                          hintText: '시트 선택',
                        ).copyWith(labelText: '워크북 시트'),
                        items: [
                          for (final name in _workbookSheets.keys)
                            DropdownMenuItem<String>(
                              value: name,
                              child: Text(
                                name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (name) {
                          if (name != null) _selectSheet(name);
                        },
                      ),
                    ],
                    if (_isProcessing) ...[
                      const SizedBox(height: TdaySpace.s12),
                      const LinearProgressIndicator(),
                    ],
                  ],
                ),
              ),
            if (_mode == StatementImportSourceMode.spreadsheet &&
                _currentHeaders.isNotEmpty &&
                _columnMapping != null)
              StatementColumnMappingCard(
                headers: _currentHeaders,
                mapping: _columnMapping!,
                onChanged: _updateColumnMapping,
              ),
            if (_mode == StatementImportSourceMode.screenshotOcr)
              ScreenshotOcrSourceCard(
                isDesktop: _isDesktop,
                isProcessing: _isProcessing,
                imageBytesList: _ocrImages,
                referenceYear: widget.clock().toLocal().year,
                overrideYear: _overrideYear,
                hasCandidates: _candidates.isNotEmpty,
                onPickImages: _pickOcrImagesFromSource,
                onTakePhoto: _takeOcrPhoto,
                onPasteClipboard: _pasteClipboardImage,
                onRemoveImage: _removeOcrImage,
                onOverrideYearChanged: _changeOverrideYear,
                onRunAiPolish: _runAiPolish,
              ),
            if (_mode == StatementImportSourceMode.pastedText)
              TdayAuthoringSectionCard(
                icon: Icons.text_snippet_outlined,
                title: '명세서 표 · 문자 붙여넣기',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const ValueKey('stmt_paste_text_field'),
                      controller: _pasteController,
                      maxLines: 5,
                      decoration: TdayAuthoringInputDecoration.of(
                        context,
                        hintText: '엑셀 표(탭 구분) 또는 [Web발신] 카드 승인 문자를 붙여넣으세요.',
                      ),
                    ),
                    const SizedBox(height: TdaySpace.s8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.tonalIcon(
                        key: const ValueKey('stmt_parse_paste_btn'),
                        onPressed: _parsePastedText,
                        icon: const Icon(Icons.preview_outlined, size: 18),
                        label: const Text('미리보기 분석'),
                      ),
                    ),
                  ],
                ),
              ),
            if (_errorMessage != null)
              Container(
                padding: const EdgeInsets.all(TdaySpace.s12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(TdayRadius.md),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 18,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(width: TdaySpace.s8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_candidates.isNotEmpty) ...[
              StatementImportSummaryBar(
                totalCount: _candidates.length,
                selectedCount: selectedList.length,
                netExpenseKrw: netExpense,
                cancelledCount: cancelledCount,
                incomeCount: incomeCount,
                duplicateCount: duplicateCount,
                reviewCount: reviewCount,
                excludeDuplicates: _excludeDuplicates,
                autoLinkActivities: _autoLinkActivities,
                onToggleExcludeDuplicates: _toggleExcludeDuplicates,
                onToggleAutoLinkActivities: (v) =>
                    setState(() => _autoLinkActivities = v),
                onToggleSelectAll: _toggleSelectAll,
              ),
              TdayAuthoringSectionCard(
                icon: Icons.fact_check_outlined,
                title: '가져올 내역 미리보기',
                badgeText: '${_candidates.length}건',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < visibleCount; i++)
                      StatementCandidateRowTile(
                        candidate: _candidates[i],
                        onToggleSelected: (v) {
                          final next = [..._candidates];
                          next[i] = next[i].copyWith(selected: v);
                          setState(() => _candidates = next);
                        },
                        onCycleKind: () => _cycleKind(i),
                        onEdit: () => _editCandidate(i),
                      ),
                    if (_candidates.length > visibleCount)
                      TextButton(
                        onPressed: () =>
                            setState(() => _visibleLimit += _pageStep),
                        child: Text(
                          '더 보기 (${_candidates.length - visibleCount}건 남음)',
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
