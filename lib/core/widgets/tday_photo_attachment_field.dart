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

/// Unified photo & video attachment field supporting camera, gallery/local
/// media, Google Drive, clipboard paste, thumbnails, and full-screen preview.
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

  static const _videoExtensions = {
    '.mp4',
    '.mov',
    '.m4v',
    '.webm',
    '.avi',
    '.mkv',
    '.3gp',
  };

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

  bool _isVideoPath(String path) {
    final lower = path.toLowerCase();
    return _videoExtensions.any(lower.endsWith);
  }

  String _fileNameOf(String path) {
    final parts = path.split(RegExp(r'[/\\]'));
    return parts.isEmpty ? path : parts.last;
  }

  String _formatFileSize(File file) {
    try {
      if (!file.existsSync()) return '파일 정보 없음';
      final bytes = file.lengthSync();
      if (bytes < 1024) return '$bytes B';
      if (bytes < 1024 * 1024) {
        return '${(bytes / 1024).toStringAsFixed(1)} KB';
      }
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    } catch (_) {
      return '파일 정보 없음';
    }
  }

  Future<void> _pasteFromClipboard() async {
    final pasted = await ClipboardImageHelper.tryReadClipboardImageFile();
    if (!mounted) return;
    if (pasted != null) {
      widget.onChanged([...widget.photoPaths, pasted]);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('클립보드 이미지를 첨부했습니다.')));
    } else {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('클립보드에 이미지가 없습니다.')));
    }
  }

  Future<void> _pickCameraPhoto() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.camera);
      if (picked != null && mounted) {
        widget.onChanged([...widget.photoPaths, picked.path]);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('카메라로 사진을 찍지 못했습니다.')));
    }
  }

  Future<void> _pickCameraVideo() async {
    try {
      final picked = await ImagePicker().pickVideo(source: ImageSource.camera);
      if (picked != null && mounted) {
        widget.onChanged([...widget.photoPaths, picked.path]);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('동영상을 촬영하지 못했습니다.')));
    }
  }

  Future<void> _pickMobileGallery() async {
    try {
      final picked = await ImagePicker().pickMultipleMedia();
      if (picked.isNotEmpty && mounted) {
        widget.onChanged([...widget.photoPaths, ...picked.map((f) => f.path)]);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('갤러리 미디어를 불러오지 못했습니다.')));
    }
  }

  Future<void> _pickDesktopMedia() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.media);
      final paths = files
          .map((f) => f.path)
          .whereType<String>()
          .where((p) => p.isNotEmpty)
          .toList();
      if (paths.isNotEmpty && mounted) {
        widget.onChanged([...widget.photoPaths, ...paths]);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('미디어를 불러오지 못했습니다.')));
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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: TdaySpace.s8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: _isDesktop
                ? [
                    ListTile(
                      leading: const Icon(Icons.folder_open_outlined),
                      title: const Text('로컬에서 사진·동영상 선택'),
                      subtitle: const Text('PC 폴더에서 이미지 또는 동영상 첨부'),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _pickDesktopMedia();
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.cloud_outlined),
                      title: const Text('구글 클라우드에서 가져오기'),
                      subtitle: const Text('Google Drive 사진·미디어 불러오기'),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _pickFromGoogleDrive();
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.content_paste_rounded),
                      title: const Text('클립보드에서 붙여넣기'),
                      subtitle: const Text('복사한 이미지 바로 첨부 (Ctrl+V)'),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _pasteFromClipboard();
                      },
                    ),
                  ]
                : [
                    ListTile(
                      leading: const Icon(Icons.photo_camera_outlined),
                      title: const Text('카메라에서 찍기'),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _pickCameraPhoto();
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.photo_library_outlined),
                      title: const Text('갤러리에서 가져오기'),
                      subtitle: const Text('사진 및 동영상 선택'),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _pickMobileGallery();
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.cloud_outlined),
                      title: const Text('클라우드에서 가져오기'),
                      subtitle: const Text('Google Drive 미디어 불러오기'),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _pickFromGoogleDrive();
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.videocam_outlined),
                      title: const Text('동영상 찍기'),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _pickCameraVideo();
                      },
                    ),
                  ],
          ),
        ),
      ),
    );
  }

  void _openFullScreenViewer(String path) {
    final isVideo = _isVideoPath(path);
    final file = File(path);
    final fileName = _fileNameOf(path);

    showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        final tt = Theme.of(ctx).textTheme;
        return Dialog.fullscreen(
          backgroundColor: cs.scrim.withValues(alpha: 0.94),
          child: SafeArea(
            child: Stack(
              children: [
                Center(
                  child: isVideo
                      ? Container(
                          margin: const EdgeInsets.all(TdaySpace.s24),
                          padding: const EdgeInsets.all(TdaySpace.s24),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(TdayRadius.xl),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.play_circle_fill_rounded,
                                size: 64,
                                color: cs.primary,
                              ),
                              const SizedBox(height: TdaySpace.s12),
                              Text(
                                fileName,
                                style: tt.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: TdaySpace.s4),
                              Text(
                                _formatFileSize(file),
                                style: tt.bodySmall?.tabular.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: TdaySpace.s8),
                              Text(
                                path,
                                style: tt.labelSmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                                textAlign: TextAlign.center,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        )
                      : InteractiveViewer(
                          minScale: 0.5,
                          maxScale: 4.0,
                          child: Image.file(
                            file,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.broken_image_outlined,
                                  size: 48,
                                  color: cs.onInverseSurface,
                                ),
                                const SizedBox(height: TdaySpace.s8),
                                Text(
                                  fileName,
                                  style: tt.bodyMedium?.copyWith(
                                    color: cs.onInverseSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
                Positioned(
                  top: TdaySpace.s12,
                  right: TdaySpace.s12,
                  child: IconButton.filledTonal(
                    tooltip: '닫기',
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final dropzoneHeight = _isDesktop ? 116.0 : 400.0;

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
                    Icons.perm_media_outlined,
                    size: 18,
                    color: tday.authoringCardFg,
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Expanded(
                    child: Text(
                      '사진 · 동영상 첨부',
                      style: tt.labelLarge?.copyWith(
                        color: tday.authoringCardFg,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (widget.photoPaths.isNotEmpty)
                    Text(
                      '${widget.photoPaths.length}건',
                      style: tt.labelSmall?.tabular.copyWith(color: cs.primary),
                    ),
                ],
              ),
              const SizedBox(height: TdaySpace.s8),
              if (widget.photoPaths.isEmpty)
                InkWell(
                  key: const ValueKey('media_attachment_dropzone'),
                  onTap: () {
                    _focusNode.requestFocus();
                    _showSourceSheet();
                  },
                  borderRadius: BorderRadius.circular(TdayRadius.md),
                  child: Container(
                    width: double.infinity,
                    height: dropzoneHeight,
                    padding: const EdgeInsets.all(TdaySpace.s16),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(TdayRadius.md),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.add_photo_alternate_outlined,
                          size: _isDesktop ? 30 : 40,
                          color: cs.primary,
                        ),
                        const SizedBox(height: TdaySpace.s8),
                        Text(
                          _isDesktop
                              ? '클릭하여 사진·동영상 선택 · Ctrl+V 붙여넣기'
                              : '탭하여 카메라 · 갤러리 · 클라우드에서 첨부',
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
                SizedBox(
                  height: 92,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.photoPaths.length + 1,
                    separatorBuilder: (_, _) =>
                        const SizedBox(width: TdaySpace.s8),
                    itemBuilder: (context, i) {
                      if (i == widget.photoPaths.length) {
                        return InkWell(
                          onTap: _showSourceSheet,
                          borderRadius: BorderRadius.circular(TdayRadius.md),
                          child: Container(
                            width: 88,
                            height: 88,
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerLowest,
                              borderRadius: BorderRadius.circular(
                                TdayRadius.md,
                              ),
                              border: Border.all(color: cs.outlineVariant),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.add_rounded, color: cs.primary),
                                const SizedBox(height: 2),
                                Text(
                                  '추가',
                                  style: tt.labelSmall?.copyWith(
                                    color: cs.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      final path = widget.photoPaths[i];
                      final isVideo = _isVideoPath(path);
                      final fileName = _fileNameOf(path);

                      return Stack(
                        children: [
                          InkWell(
                            onTap: () => _openFullScreenViewer(path),
                            borderRadius: BorderRadius.circular(TdayRadius.md),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(
                                TdayRadius.md,
                              ),
                              child: SizedBox(
                                width: 88,
                                height: 88,
                                child: isVideo
                                    ? Container(
                                        color: cs.surfaceContainerHighest,
                                        padding: const EdgeInsets.all(6),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.play_circle_fill_rounded,
                                              size: 32,
                                              color: cs.primary,
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              fileName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: tt.labelSmall?.copyWith(
                                                fontSize: 10,
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    : Image.file(
                                        File(path),
                                        width: 88,
                                        height: 88,
                                        cacheWidth: 200,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => Container(
                                          width: 88,
                                          height: 88,
                                          color: cs.surfaceContainerHigh,
                                          child: const Icon(
                                            Icons.broken_image_outlined,
                                          ),
                                        ),
                                      ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 4,
                            right: 4,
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
                                  alpha: 0.72,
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
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
