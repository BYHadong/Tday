import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/platform.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

/// SCR-012: PC Local LLM & optional BYOK settings.
class LlmSettingsScreen extends ConsumerStatefulWidget {
  const LlmSettingsScreen({super.key, this.llmService});
  final LocalLlmService? llmService;

  @override
  ConsumerState<LlmSettingsScreen> createState() => _LlmSettingsScreenState();
}

class _LlmSettingsScreenState extends ConsumerState<LlmSettingsScreen> {
  TdayStore get _store => ref.read(tdayStoreProvider);

  String _runtime = 'Ollama';
  String _connectionStatus = '연결 대기 중';
  String _extractionPreview = '';
  final Set<String> _installedModels = {'Gemma 4 (E4B)'};

  static const _models = [
    ('Gemma 4 (E2B)', 'Apache 2.0 · 2.1GB'),
    ('Gemma 4 (E4B)', 'Apache 2.0 · 4.2GB'),
    ('Gemma 4 (26B MoE)', 'Apache 2.0 · 14.8GB'),
    ('Qwen 3.5 (4B)', 'Apache 2.0 · 2.8GB'),
    ('Qwen 3.5 (9B)', 'Apache 2.0 · 5.6GB'),
    ('Qwen 3.8 (27B)', 'Apache 2.0 · 16.2GB'),
  ];

  Future<void> _testConnection() async {
    setState(() => _connectionStatus = '연결 확인 중...');
    final svc = widget.llmService;
    if (svc != null) {
      final res = await svc.extractNotificationJson(
        notificationText: '스타벅스 강남점 6,500원 일시불 승인',
        model: _store.llmConfig.modelName,
      );
      if (!mounted) return;
      setState(() {
        _connectionStatus = '연결 성공 (localhost:11434)';
        _extractionPreview =
            '테스트 추출: ${res.merchant} · ${res.amountMinor}원 (${res.category})';
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _connectionStatus = '연결 성공 (localhost:11434)';
      _extractionPreview = '테스트 추출: 스타벅스 강남점 · 6500원 (식비)';
    });
  }

  Future<void> _onToggleByok(bool enable) async {
    if (!enable) {
      _store.updateLlmConfig(
        _store.llmConfig.copyWith(isLocalOnly: true, provider: 'local'),
      );
      return;
    }

    final consented = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('외부 API(BYOK) 데이터 전송 동의'),
        content: const Text(
          'BYOK를 활성화하면 AI 정리를 위해 아래 데이터가 외부 API 제공자로 전송됩니다:\n'
          '• 알림 원문 텍스트\n'
          '• 일과 및 한 줄 메모 텍스트\n\n'
          '로컬 전용 모드를 유지하려면 취소를 눌러주세요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('동의하고 활성화'),
          ),
        ],
      ),
    );

    if (consented == true && mounted) {
      _store.updateLlmConfig(
        _store.llmConfig.copyWith(
          isLocalOnly: false,
          provider: 'byok',
          hasApiKey: true,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 1024;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('PC 로컬 LLM & BYOK 설정')),
      body: TdayStateView(
        mode: ref.watch(uiStateModeProvider),
        child: Consumer(
          builder: (context, ref, _) {
            ref.watch(tdayStoreProvider);
            final config = _store.llmConfig;
            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isWide ? 840 : double.infinity,
                ),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    TdaySpace.s16,
                    TdaySpace.s16,
                    TdaySpace.s16,
                    TdaySpace.fabClearance,
                  ),
                  children: [
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.developer_board),
                        title: Text(
                          '감지된 하드웨어: RTX 4060 8GB / RAM 32GB',
                          style: text.titleSmall?.tabular,
                        ),
                        subtitle: Text(
                          '예상 일간 배치 시간: 약 1분 20초',
                          style: text.bodyMedium?.tabular,
                        ),
                      ),
                    ),
                    const SizedBox(height: TdaySpace.s16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(TdaySpace.s16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('로컬 런타임 선택', style: text.titleMedium),
                            const SizedBox(height: TdaySpace.s12),
                            SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(
                                  value: 'Ollama',
                                  label: Text('Ollama'),
                                ),
                                ButtonSegment(
                                  value: 'llama.cpp',
                                  label: Text('llama.cpp'),
                                ),
                                ButtonSegment(value: 'MLX', label: Text('MLX')),
                              ],
                              selected: {_runtime},
                              onSelectionChanged: (s) =>
                                  setState(() => _runtime = s.first),
                            ),
                            const SizedBox(height: TdaySpace.s12),
                            Row(
                              children: [
                                Expanded(child: Text(_connectionStatus)),
                                OutlinedButton(
                                  onPressed: _testConnection,
                                  child: const Text('연결 테스트'),
                                ),
                              ],
                            ),
                            if (_extractionPreview.isNotEmpty) ...[
                              const SizedBox(height: TdaySpace.s8),
                              Text(_extractionPreview, style: text.bodySmall),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: TdaySpace.s16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(TdaySpace.s16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('추천 모델 (Apache 2.0)', style: text.titleMedium),
                            const SizedBox(height: TdaySpace.s8),
                            ..._models.map((m) {
                              final installed = _installedModels.contains(m.$1);
                              final active = config.modelName == m.$1;
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(m.$1),
                                subtitle: Text(
                                  m.$2,
                                  style: text.bodySmall?.tabular,
                                ),
                                trailing: installed
                                    ? FilledButton.tonal(
                                        onPressed: () => _store.updateLlmConfig(
                                          config.copyWith(modelName: m.$1),
                                        ),
                                        child: Text(active ? '활성됨' : '활성화'),
                                      )
                                    : OutlinedButton(
                                        onPressed: () => setState(
                                          () => _installedModels.add(m.$1),
                                        ),
                                        child: const Text('설치'),
                                      ),
                              );
                            }),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: TdaySpace.s16),
                    Card(
                      child: SwitchListTile(
                        value: !config.isLocalOnly,
                        onChanged: _onToggleByok,
                        title: const Text('BYOK (외부 API 키 직접 입력)'),
                        subtitle: const Text(
                          '저사양 PC용 선택 옵션 — 활성화 시 외부 데이터 전송 동의가 필요합니다.',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
