import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform.dart';
import '../../../theme/tday_theme.dart';
import '../data/llm_runtime_controller.dart';
import 'llm_strings.dart';

/// Detected GPU/VRAM/RAM and the recommended model tier.
class HardwareCard extends StatelessWidget {
  const HardwareCard({super.key, required this.state});

  final LlmRuntimeState state;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final profile = state.hardware;
    final String body;
    String? tier;
    if (!state.isHardwareChecked) {
      body = LlmStrings.hardwareDetecting;
    } else if (profile == null) {
      body = LlmStrings.hardwareUnknown;
    } else {
      body = LlmStrings.hardwareSummary(profile);
      tier = LlmStrings.recommendedTier(profile.tier);
    }
    return Card(
      child: ListTile(
        leading: const Icon(Icons.developer_board),
        title: Text(LlmStrings.hardwareTitle, style: text.titleSmall),
        subtitle: Text(
          tier == null ? body : '$body\n$tier',
          style: text.bodyMedium?.tabular,
        ),
        isThreeLine: tier != null,
      ),
    );
  }
}

/// Live Ollama connection, the active model and a real test extraction.
class RuntimeCard extends ConsumerWidget {
  const RuntimeCard({
    super.key,
    required this.state,
    required this.activeModel,
  });

  final LlmRuntimeState state;
  final String activeModel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final runtime = ref.read(llmRuntimeProvider.notifier);
    final isConnected = state.connection == OllamaConnection.connected;
    final hasActive = state.isInstalled(activeModel);
    final status = switch (state.connection) {
      OllamaConnection.checking => LlmStrings.checking,
      OllamaConnection.connected => LlmStrings.connected(
        state.installed.length,
      ),
      OllamaConnection.notRunning => LlmStrings.notRunning,
    };
    final result = state.testResult;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(LlmStrings.runtimeTitle, style: text.titleMedium),
            const SizedBox(height: TdaySpace.s8),
            Text(
              status,
              style: text.bodyMedium?.copyWith(
                color: isConnected ? scheme.onSurface : scheme.error,
              ),
            ),
            if (isConnected) ...[
              const SizedBox(height: TdaySpace.s4),
              Text(
                hasActive
                    ? LlmStrings.activeModel(activeModel)
                    : LlmStrings.activeModelMissing,
                style: text.bodySmall,
              ),
            ],
            const SizedBox(height: TdaySpace.s12),
            Wrap(
              spacing: TdaySpace.s8,
              runSpacing: TdaySpace.s8,
              children: [
                OutlinedButton(
                  onPressed: runtime.refresh,
                  child: const Text(LlmStrings.recheck),
                ),
                if (state.connection == OllamaConnection.notRunning)
                  FilledButton.tonalIcon(
                    onPressed: _openOllamaDownloadPage,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text(LlmStrings.installOllama),
                  ),
                FilledButton.tonal(
                  onPressed: isConnected && hasActive
                      ? runtime.runTestExtraction
                      : null,
                  child: const Text(LlmStrings.testExtraction),
                ),
              ],
            ),
            if (result != null) ...[
              const SizedBox(height: TdaySpace.s8),
              Text(result, style: text.bodySmall?.tabular),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openOllamaDownloadPage() async {
    const url = 'https://ollama.com/download';
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', url]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [url]);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [url]);
      }
    } catch (_) {
      // Ignore launch failures in headless test environments.
    }
  }
}

/// Recommended models with real install state and download progress.
class ModelsCard extends ConsumerWidget {
  const ModelsCard({super.key, required this.state, required this.activeModel});

  final LlmRuntimeState state;
  final String activeModel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final recommendedTier = state.hardware?.tier;
    final others = state.installed
        .where(
          (name) =>
              !kRecommendedLlmModels.any((m) => ollamaTagMatches(name, m.tag)),
        )
        .toList(growable: false);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(LlmStrings.modelsTitle, style: text.titleMedium),
            if (state.connection == OllamaConnection.notRunning)
              Padding(
                padding: const EdgeInsets.only(top: TdaySpace.s4),
                child: Text(LlmStrings.needsOllama, style: text.bodySmall),
              ),
            const SizedBox(height: TdaySpace.s8),
            for (final model in kRecommendedLlmModels)
              _ModelTile(
                tag: model.tag,
                title: model.label,
                subtitle: '${model.tag} · ${model.sizeLabel}',
                isRecommended: model.tier == recommendedTier,
                state: state,
                activeModel: activeModel,
              ),
            if (others.isNotEmpty) ...[
              const Divider(height: TdaySpace.s24),
              Text(LlmStrings.otherModels, style: text.titleSmall),
              for (final name in others)
                _ModelTile(
                  tag: name,
                  title: name,
                  subtitle: '',
                  isRecommended: false,
                  state: state,
                  activeModel: activeModel,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModelTile extends ConsumerWidget {
  const _ModelTile({
    required this.tag,
    required this.title,
    required this.subtitle,
    required this.isRecommended,
    required this.state,
    required this.activeModel,
  });

  final String tag;
  final String title;
  final String subtitle;
  final bool isRecommended;
  final LlmRuntimeState state;
  final String activeModel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final runtime = ref.read(llmRuntimeProvider.notifier);
    final isPulling = state.pulls.containsKey(tag);
    final progress = state.pulls[tag];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Row(
        children: [
          Flexible(child: Text(title)),
          if (isRecommended) ...[
            const SizedBox(width: TdaySpace.s8),
            const _RecommendedBadge(),
          ],
        ],
      ),
      subtitle: isPulling
          ? Padding(
              padding: const EdgeInsets.only(top: TdaySpace.s4),
              child: LinearProgressIndicator(value: progress),
            )
          : (subtitle.isEmpty
                ? null
                : Text(subtitle, style: text.bodySmall?.tabular)),
      trailing: _ModelAction(
        isInstalled: state.isInstalled(tag),
        isActive: ollamaTagMatches(activeModel, tag),
        isPulling: isPulling,
        progress: progress,
        hasFailed: state.pullErrors.contains(tag),
        canInstall: state.connection == OllamaConnection.connected,
        onInstall: () => runtime.install(tag),
        onActivate: () => runtime.activate(tag),
      ),
    );
  }
}

class _ModelAction extends StatelessWidget {
  const _ModelAction({
    required this.isInstalled,
    required this.isActive,
    required this.isPulling,
    required this.progress,
    required this.hasFailed,
    required this.canInstall,
    required this.onInstall,
    required this.onActivate,
  });

  final bool isInstalled;
  final bool isActive;
  final bool isPulling;
  final double? progress;
  final bool hasFailed;
  final bool canInstall;
  final VoidCallback onInstall;
  final VoidCallback onActivate;

  @override
  Widget build(BuildContext context) {
    if (isPulling) {
      final value = progress;
      return Text(
        value == null
            ? LlmStrings.installing
            : '${LlmStrings.installing} ${(value * 100).round()}%',
        style: Theme.of(context).textTheme.labelLarge?.tabular,
      );
    }
    if (isInstalled) {
      return FilledButton.tonal(
        onPressed: isActive ? null : onActivate,
        child: Text(isActive ? LlmStrings.active : LlmStrings.activate),
      );
    }
    return OutlinedButton(
      onPressed: canInstall ? onInstall : null,
      child: Text(hasFailed ? LlmStrings.installFailed : LlmStrings.install),
    );
  }
}

class _RecommendedBadge extends StatelessWidget {
  const _RecommendedBadge();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s8,
        vertical: TdaySpace.s4,
      ),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(TdayRadius.sm),
      ),
      child: Text(
        LlmStrings.recommendedBadge,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: scheme.onPrimaryContainer),
      ),
    );
  }
}
