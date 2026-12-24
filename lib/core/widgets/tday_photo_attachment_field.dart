import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path_provider/path_provider.dart';

import '../../theme/tday_theme.dart';
import '../platform/cloud_backup/google_drive_photo_service.dart';

/// Reads clipboard image bytes on desktop (`pasteboard`) and Android (`MethodChannel`).
abstract final class ClipboardImageHelper {
  static const _storageChannel = MethodChannel('com.byhadong.tday/storage');

  static Future<String?> tryReadClipboardImageFile() async {
    try {
      final bytes = await Pasteboard.image;
      if (bytes != null && bytes.isNotEmpty) {
        return await _persistAttachmentBytes(bytes, ext: 'png');
      }
      final files = await Pasteboard.files();
      for (final path in files) {
        final lower = path.toLowerCase();
        if (lower.endsWith('.png') ||
            lower.endsWith('.jpg') ||
            lower.endsWith('.jpeg') ||
            lower.endsWith('.webp')) {
          if (File(path).existsSync()) return path;
        }
      }
    } catch (_) {
      // Fallback to Android native clipboard image reader below.
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final raw = await _storageChannel.invokeMethod<Uint8List>(
          'readClipboardImage',
        );
        if (raw != null && raw.isNotEmpty) {
          return await _persistAttachmentBytes(raw, ext: 'png');
        }
      } catch (_) {
        // Ignore when clipboard has no image.
      }
    }
    return null;
  }

  static Future<String> _persistAttachmentBytes(
    Uint8List bytes, {
    required String ext,
  }) async {
    final appDir = await getApplicationSupportDirectory();
    final dir = Directory('${appDir.path}${Platform.pathSeparator}attachments');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final file = File(
      '${dir.path}${Platform.pathSeparator}clip_${DateTime.now().microsecondsSinceEpoch}.$ext',
    );
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }
}

/// Unified photo attachment field supporting clipboard paste, local file/gallery,
/// and Google Drive selection.
class TdayPhotoAttachmentField extends StatefulWidget {
  const TdayPhotoAttachmentField({
    super.key,
    required this.photoPaths,
    required this.onChanged,
  });

  final List<String> photoPaths;
  final ValueChanged<List<String>> onChanged;

  @override
  State<TdayPhotoAttachmentField> createState() =>
      _TdayPhotoAttachmentFieldState();
}

class _TdayPhotoAttachmentFieldState extends State<TdayPhotoAttachmentField> {
  final FocusNode _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  bool get _isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux);

  Future<void> _pasteFromClipboard({bool openSheetIfEmpty = false}) async {
    final pasted = await ClipboardImageHelper.tryReadClipboardImageFile();
    if (!mounted) return;
    if (pasted != null) {
      widget.onChanged([...widget.photoPaths, pasted]);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('클립보드 이미지를 첨부했습니다.')));
      return;
    }
    if (openSheetIfEmpty) {
      await _showSourceSheet();
    } else {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('클립보드에 이미지가 없습니다.')));
    }
  }

  Future<void> _pickLocal() async {
    try {
      if (_isDesktop) {
        final files = await FilePicker.pickFiles(type: FileType.image);
        final path = files.firstOrNull?.path;
        if (path != null && path.isNotEmpty && mounted) {
          widget.onChanged([...widget.photoPaths, path]);
        }
      } else {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
        );
        if (picked != null && mounted) {
          widget.onChanged([...widget.photoPaths, picked.path]);
        }
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('이미지를 불러오지 못했습니다.')));
    }
  }

  Future<void> _pickFromGoogleDrive() async {
    final path = await showGoogleDrivePhotoPickerSheet(context);
    if (path != null && path.isNotEmpty && mounted) {
      widget.onChanged([...widget.photoPaths, path]);
    }
  }

  Future<void> _showSourceSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('로컬에서 선택'),
              subtitle: const Text('기기 사진첩 또는 이미지 파일 선택'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickLocal();
              },
            ),
            ListTile(
              leading: const Icon(Icons.cloud_outlined),
              title: const Text('구글 클라우드에서 선택'),
              subtitle: const Text('Google Drive 이미지 불러오기'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickFromGoogleDrive();
              },
            ),
            ListTile(
              leading: const Icon(Icons.content_paste_rounded),
              title: const Text('클립보드에서 붙여넣기'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pasteFromClipboard();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyV, control: true): () =>
            _pasteFromClipboard(),
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true): () =>
            _pasteFromClipboard(),
      },
      child: Focus(
        focusNode: _focusNode,
        child: Container(
          padding: const EdgeInsets.all(TdaySpace.s12),
          decoration: BoxDecoration(
            color: tday.authoringFieldBg,
            borderRadius: BorderRadius.circular(TdayRadius.md),
            border: Border.all(color: tday.authoringCardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.photo_outlined,
                    size: 18,
                    color: tday.authoringCardFg,
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: Text(
                      '사진 첨부',
                      style: tt.labelLarge?.copyWith(
                        color: tday.authoringCardFg,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (widget.photoPaths.isNotEmpty)
                    Text(
                      '${widget.photoPaths.length}장',
                      style: tt.labelSmall?.tabular.copyWith(color: cs.primary),
                    ),
                ],
              ),
              const SizedBox(height: TdaySpace.s8),
              if (widget.photoPaths.isEmpty)
                InkWell(
                  onTap: () {
                    _focusNode.requestFocus();
                    if (_isDesktop) {
                      _showSourceSheet();
                    } else {
                      _pasteFromClipboard(openSheetIfEmpty: true);
                    }
                  },
                  borderRadius: BorderRadius.circular(TdayRadius.md),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: TdaySpace.s12,
                      vertical: TdaySpace.s8,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(TdayRadius.md),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 28,
                          color: cs.primary,
                        ),
                        const SizedBox(height: TdaySpace.s4),
                        Text(
                          _isDesktop
                              ? '클릭하여 사진 선택 · Ctrl+V 붙여넣기'
                              : '탭하여 클립보드 붙여넣기 또는 사진 선택',
                          textAlign: TextAlign.center,
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Wrap(
                  spacing: TdaySpace.s8,
                  runSpacing: TdaySpace.s8,
                  children: [
                    for (var i = 0; i < widget.photoPaths.length; i++)
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(TdayRadius.md),
                            child: Image.file(
                              File(widget.photoPaths[i]),
                              width: 84,
                              height: 84,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Container(
                                width: 84,
                                height: 84,
                                color: cs.surfaceContainerHigh,
                                child: const Icon(Icons.broken_image_outlined),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 2,
                            right: 2,
                            child: InkWell(
                              onTap: () {
                                final next = List<String>.from(
                                  widget.photoPaths,
                                )..removeAt(i);
                                widget.onChanged(next);
                              },
                              child: CircleAvatar(
                                radius: 11,
                                backgroundColor: cs.scrim.withValues(
                                  alpha: 0.7,
                                ),
                                child: Icon(
                                  Icons.close,
                                  size: 14,
                                  color: cs.onPrimary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              const SizedBox(height: TdaySpace.s8),
              Wrap(
                spacing: TdaySpace.s8,
                runSpacing: TdaySpace.s8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _pickLocal,
                    icon: const Icon(Icons.folder_open_outlined, size: 16),
                    label: const Text('로컬에서 선택'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _pickFromGoogleDrive,
                    icon: const Icon(Icons.cloud_outlined, size: 16),
                    label: const Text('구글 클라우드에서 선택'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
