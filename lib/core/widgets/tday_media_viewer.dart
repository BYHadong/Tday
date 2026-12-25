import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';
import '../platform/cloud_backup/google_drive_live_sync.dart';
import '../platform/cloud_backup/google_drive_photo_service.dart';

const _tdayVideoExtensions = {
  '.mp4',
  '.mov',
  '.m4v',
  '.webm',
  '.avi',
  '.mkv',
  '.3gp',
};

/// Returns `true` when [path] has a supported video file extension.
bool isTdayVideoPath(String path) {
  final lower = path.toLowerCase();
  return _tdayVideoExtensions.any(lower.endsWith);
}

String _tdayMediaFileName(String path) {
  final parts = path.split(RegExp(r'[/\\]'));
  return parts.isEmpty ? path : parts.last;
}

String _tdayFormatFileSize(File file) {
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

/// Opens a full-screen viewer for [paths] starting at [initialIndex].
Future<void> showTdayMediaViewer(
  BuildContext context, {
  required List<String> paths,
  Map<String, String> photoCloudIds = const {},
  int initialIndex = 0,
}) {
  if (paths.isEmpty) return Future<void>.value();
  final safeInitial = initialIndex.clamp(0, paths.length - 1);
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (_) => _TdayMediaViewerDialog(
      paths: paths,
      photoCloudIds: photoCloudIds,
      initialIndex: safeInitial,
    ),
  );
}

class _TdayMediaViewerDialog extends StatefulWidget {
  const _TdayMediaViewerDialog({
    required this.paths,
    required this.photoCloudIds,
    required this.initialIndex,
  });

  final List<String> paths;
  final Map<String, String> photoCloudIds;
  final int initialIndex;

  @override
  State<_TdayMediaViewerDialog> createState() => _TdayMediaViewerDialogState();
}

class _TdayMediaViewerDialogState extends State<_TdayMediaViewerDialog> {
  late final PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Dialog.fullscreen(
      backgroundColor: cs.scrim.withValues(alpha: 0.94),
      child: SafeArea(
        child: Stack(
          children: [
            PageView.builder(
              controller: _pageController,
              itemCount: widget.paths.length,
              onPageChanged: (idx) => setState(() => _currentIndex = idx),
              itemBuilder: (ctx, i) {
                final path = widget.paths[i];
                final isVideo = isTdayVideoPath(path);
                final file = File(path);
                final fileName = _tdayMediaFileName(path);

                return Center(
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
                                _tdayFormatFileSize(file),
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
                          child: TdayCloudImage(
                            localPath: path,
                            driveFileId:
                                widget.photoCloudIds[path] ??
                                widget.photoCloudIds[fileName],
                            fit: BoxFit.contain,
                            errorIconColor: cs.onInverseSurface,
                          ),
                        ),
                );
              },
            ),
            Positioned(
              top: TdaySpace.s12,
              right: TdaySpace.s12,
              child: IconButton.filledTonal(
                tooltip: '닫기',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
            if (widget.paths.length > 1)
              Positioned(
                bottom: TdaySpace.s16,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: TdaySpace.s12,
                      vertical: TdaySpace.s4,
                    ),
                    decoration: BoxDecoration(
                      color: cs.scrim.withValues(alpha: 0.68),
                      borderRadius: BorderRadius.circular(TdayRadius.full),
                    ),
                    child: Text(
                      '${_currentIndex + 1} / ${widget.paths.length}',
                      style: tt.labelMedium?.tabular.copyWith(
                        color: cs.onPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Displays a local image file, automatically downloading from `Tday/media/`
/// when [localPath] is missing locally and [driveFileId] is known.
class TdayCloudImage extends ConsumerStatefulWidget {
  const TdayCloudImage({
    super.key,
    required this.localPath,
    this.driveFileId,
    this.width,
    this.height,
    this.cacheWidth,
    this.fit = BoxFit.cover,
    this.errorIconColor,
  });

  final String localPath;
  final String? driveFileId;
  final double? width;
  final double? height;
  final int? cacheWidth;
  final BoxFit fit;
  final Color? errorIconColor;

  @override
  ConsumerState<TdayCloudImage> createState() => _TdayCloudImageState();
}

class _TdayCloudImageState extends ConsumerState<TdayCloudImage> {
  String? _resolvedPath;
  bool _loading = false;
  bool _failed = false;
  bool _pendingResolve = false;

  @override
  void initState() {
    super.initState();
    _initResolveState();
  }

  @override
  void didUpdateWidget(covariant TdayCloudImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.localPath != widget.localPath ||
        oldWidget.driveFileId != widget.driveFileId) {
      _initResolveState();
    }
  }

  /// Updates fields synchronously without calling `setState()` during lifecycle
  /// hooks; defers async cache/Drive resolution via microtask.
  void _initResolveState() {
    if (File(widget.localPath).existsSync()) {
      _resolvedPath = widget.localPath;
      _loading = false;
      _failed = false;
      _pendingResolve = false;
      return;
    }
    final driveId = widget.driveFileId;
    if (driveId == null || driveId.isEmpty) {
      _resolvedPath = null;
      _loading = false;
      _failed = false;
      _pendingResolve = false;
      return;
    }
    _resolvedPath = null;
    _loading = true;
    _failed = false;
    _pendingResolve = true;
    Future.microtask(() {
      if (!mounted || !_pendingResolve) return;
      _pendingResolve = false;
      _resolveAsync(driveId);
    });
  }

  Future<void> _resolveAsync(String driveId) async {
    final fileName = _tdayMediaFileName(widget.localPath);
    if (File(widget.localPath).existsSync()) {
      if (!mounted) return;
      setState(() {
        _resolvedPath = widget.localPath;
        _loading = false;
        _failed = false;
      });
      return;
    }
    final cachedPath = await GoogleDrivePhotoService.findExistingCachedPath(
      driveId,
      fileName,
    );
    if (!mounted) return;
    if (cachedPath != null) {
      setState(() {
        _resolvedPath = cachedPath;
        _loading = false;
        _failed = false;
      });
      return;
    }
    await _downloadFromDrive(driveId, allowSetLoading: false);
  }

  Future<void> _downloadFromDrive(
    String driveId, {
    bool allowSetLoading = true,
  }) async {
    final service = ref.read(googleDrivePhotoServiceProvider);
    if (service == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = false;
      });
      return;
    }
    if (allowSetLoading && mounted) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final path = await service.downloadDriveFileById(
        driveId,
        _tdayMediaFileName(widget.localPath),
      );
      if (!mounted) return;
      setState(() {
        _resolvedPath = path;
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final driveId = widget.driveFileId;
    if (driveId != null && driveId.isNotEmpty) {
      ref.listen(googleDrivePhotoServiceProvider, (prev, next) {
        if (prev == null &&
            next != null &&
            _resolvedPath == null &&
            !_loading) {
          _resolveAsync(driveId);
        }
      });
      ref.listen(googleDriveLiveSyncProvider.select((s) => s.lastSyncedAtUtc), (
        prev,
        next,
      ) {
        if (next != prev && _resolvedPath == null && !_loading) {
          _resolveAsync(driveId);
        }
      });
    }

    final cs = Theme.of(context).colorScheme;
    final path = _resolvedPath;
    if (path != null && File(path).existsSync()) {
      return Image.file(
        File(path),
        width: widget.width,
        height: widget.height,
        cacheWidth: widget.cacheWidth,
        fit: widget.fit,
        errorBuilder: (_, _, _) => _fallback(cs),
      );
    }
    if (_loading) {
      return Container(
        width: widget.width,
        height: widget.height,
        color: cs.surfaceContainerHigh,
        alignment: Alignment.center,
        child: const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_failed && (widget.driveFileId?.isNotEmpty ?? false)) {
      return Container(
        width: widget.width,
        height: widget.height,
        color: cs.surfaceContainerHigh,
        alignment: Alignment.center,
        child: IconButton(
          tooltip: '다시 다운로드',
          onPressed: () => _downloadFromDrive(widget.driveFileId!),
          icon: Icon(
            Icons.refresh_rounded,
            color: widget.errorIconColor ?? cs.onSurfaceVariant,
          ),
        ),
      );
    }
    return _fallback(cs);
  }

  Widget _fallback(ColorScheme cs) => Container(
    width: widget.width,
    height: widget.height,
    color: cs.surfaceContainerHigh,
    alignment: Alignment.center,
    child: Icon(
      Icons.photo_outlined,
      size: 20,
      color: widget.errorIconColor ?? cs.onSurfaceVariant,
    ),
  );
}

/// Compact rounded media thumbnail for list rows; tapping opens [showTdayMediaViewer].
class TdayAttachmentThumbnail extends StatelessWidget {
  const TdayAttachmentThumbnail({
    super.key,
    required this.paths,
    this.photoCloudIds = const {},
    this.size = 44,
  });

  final List<String> paths;
  final Map<String, String> photoCloudIds;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (paths.isEmpty) return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final first = paths.first;
    final isVideo = isTdayVideoPath(first);

    return Semantics(
      button: true,
      label: '첨부 사진 ${paths.length}건 보기',
      child: Tooltip(
        message: '첨부 미디어 보기',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(TdayRadius.sm),
            onTap: () => showTdayMediaViewer(
              context,
              paths: paths,
              photoCloudIds: photoCloudIds,
            ),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(TdayRadius.sm),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(TdayRadius.sm),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (isVideo)
                      Container(
                        color: cs.surfaceContainerHighest,
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.play_circle_fill_rounded,
                          size: size * 0.5,
                          color: cs.primary,
                        ),
                      )
                    else
                      TdayCloudImage(
                        localPath: first,
                        driveFileId:
                            photoCloudIds[first] ??
                            photoCloudIds[_tdayMediaFileName(first)],
                        width: size,
                        height: size,
                        cacheWidth: (size * 3).round(),
                        fit: BoxFit.cover,
                      ),
                    if (paths.length > 1)
                      Positioned(
                        right: 2,
                        bottom: 2,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: cs.scrim.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(TdayRadius.xs),
                          ),
                          child: Text(
                            '+${paths.length - 1}',
                            style: tt.labelSmall?.tabular.copyWith(
                              color: cs.onPrimary,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
