import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../data/llm_runtime_controller.dart';
import 'llm_byok_card.dart';
import 'llm_settings_cards.dart';
import 'llm_strings.dart';

/// SCR-012: PC Local LLM & optional BYOK settings.
///
/// Every value on this screen comes from the machine: detected hardware,
/// the live Ollama connection, the installed models and real downloads.
class LlmSettingsScreen extends ConsumerStatefulWidget {
  const LlmSettingsScreen({super.key});

  @override
  ConsumerState<LlmSettingsScreen> createState() => _LlmSettingsScreenState();
}

class _LlmSettingsScreenState extends ConsumerState<LlmSettingsScreen> {
  static const double _maxWideWidth = 1080;
  static const double _wideBreakpoint = 1024;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      final runtime = ref.read(llmRuntimeProvider.notifier);
      runtime.refresh();
      runtime.detectHardware();
    });
  }

  Future<void> _onToggleByok(bool enable) async {
    final store = ref.read(tdayStoreProvider);
    if (!enable) {
      store.updateLlmConfig(
        store.llmConfig.copyWith(isLocalOnly: true, provider: 'local'),
      );
      return;
    }
    final consented = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(LlmStrings.byokConsentTitle),
        content: const Text(LlmStrings.byokConsentBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(LlmStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(LlmStrings.byokAgree),
          ),
        ],
      ),
    );
    if (consented != true || !mounted) return;
    store.updateLlmConfig(
      store.llmConfig.copyWith(
        isLocalOnly: false,
        provider: 'byok',
        cloudConsentAtUtc: DateTime.now().toUtc(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    final hideAppBar = TdayDesktopShellScope.isActive(context) && isWide;
    final config = ref.watch(tdayStoreProvider.select((s) => s.llmConfig));
    final runtime = ref.watch(llmRuntimeProvider);
    return Scaffold(
      appBar: hideAppBar ? null : AppBar(title: const Text(LlmStrings.title)),
      body: TdayStateView(
        mode: ref.watch(uiStateModeProvider),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isWide ? _maxWideWidth : double.infinity,
            ),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                isWide ? TdaySpace.s24 : TdaySpace.s16,
                isWide ? TdaySpace.s24 : TdaySpace.s16,
                isWide ? TdaySpace.s24 : TdaySpace.s16,
                TdaySpace.listBottom,
              ),
              children: [
                HardwareCard(state: runtime),
                const SizedBox(height: TdaySpace.s16),
                if (isWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 6,
                        child: ModelsCard(
                          state: runtime,
                          activeModel: config.modelName,
                        ),
                      ),
                      const SizedBox(width: TdaySpace.s16),
                      Expanded(
                        flex: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            RuntimeCard(
                              state: runtime,
                              activeModel: config.modelName,
                            ),
                            const SizedBox(height: TdaySpace.s16),
                            Card(
                              child: SwitchListTile(
                                value: !config.isLocalOnly,
                                onChanged: _onToggleByok,
                                title: const Text(LlmStrings.byokTitle),
                                subtitle: const Text(LlmStrings.byokSubtitle),
                              ),
                            ),
                            const SizedBox(height: TdaySpace.s16),
                            const ByokCloudCard(),
                          ],
                        ),
                      ),
                    ],
                  )
                else ...[
                  RuntimeCard(state: runtime, activeModel: config.modelName),
                  const SizedBox(height: TdaySpace.s16),
                  ModelsCard(state: runtime, activeModel: config.modelName),
                  const SizedBox(height: TdaySpace.s16),
                  Card(
                    child: SwitchListTile(
                      value: !config.isLocalOnly,
                      onChanged: _onToggleByok,
                      title: const Text(LlmStrings.byokTitle),
                      subtitle: const Text(LlmStrings.byokSubtitle),
                    ),
                  ),
                  const SizedBox(height: TdaySpace.s16),
                  const ByokCloudCard(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
