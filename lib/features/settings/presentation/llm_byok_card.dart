import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/platform/cloud_llm_client.dart';
import '../../../core/platform/llm_router.dart';
import '../../../core/platform/secret_store.dart';
import '../../../theme/tday_theme.dart';

/// BYOK cloud LLM configuration card for SCR-012.
class ByokCloudCard extends ConsumerStatefulWidget {
  const ByokCloudCard({super.key});

  @override
  ConsumerState<ByokCloudCard> createState() => _ByokCloudCardState();
}

class _ByokCloudCardState extends ConsumerState<ByokCloudCard> {
  final _apiKeyController = TextEditingController();
  final _customModelController = TextEditingController();

  bool _obscureKey = true;
  bool _testingConnection = false;
  bool _isCustomModelInput = false;
  String? _statusMessage;
  bool _statusIsError = false;
  List<String> _fetchedModels = const [];
  String? _loadedProviderId;

  static const _customModelSentinel = '__custom__';

  @override
  void dispose() {
    _apiKeyController.dispose();
    _customModelController.dispose();
    super.dispose();
  }

  Future<void> _loadKeyForProvider(CloudLlmProvider provider) async {
    if (_loadedProviderId == provider.id) return;
    _loadedProviderId = provider.id;
    final key = await ref
        .read(secretStoreProvider)
        .read(SecretKeys.llmApiKey(provider.id));
    if (!mounted) return;
    _apiKeyController.text = key ?? '';
  }

  Future<void> _saveApiKey(CloudLlmProvider provider) async {
    final key = _apiKeyController.text.trim();
    final secretStore = ref.read(secretStoreProvider);
    final store = ref.read(tdayStoreProvider);
    if (key.isEmpty) {
      await secretStore.delete(SecretKeys.llmApiKey(provider.id));
      store.updateLlmConfig(store.llmConfig.copyWith(hasApiKey: false));
      if (mounted) {
        setState(() {
          _statusMessage = '${provider.displayName} API 키를 삭제했습니다.';
          _statusIsError = false;
        });
      }
      return;
    }
    await secretStore.write(SecretKeys.llmApiKey(provider.id), key);
    store.updateLlmConfig(
      store.llmConfig.copyWith(cloudProvider: provider.id, hasApiKey: true),
    );
    if (mounted) {
      setState(() {
        _statusMessage = '${provider.displayName} API 키를 안전하게 저장했습니다.';
        _statusIsError = false;
      });
    }
  }

  Future<void> _testConnection(CloudLlmProvider provider) async {
    final key = _apiKeyController.text.trim();
    if (key.isEmpty) {
      setState(() {
        _statusMessage = 'API 키를 먼저 입력해 주세요.';
        _statusIsError = true;
      });
      return;
    }
    setState(() {
      _testingConnection = true;
      _statusMessage = null;
    });
    try {
      final models = await ref
          .read(cloudLlmClientProvider)
          .listModels(provider: provider, apiKey: key);
      await ref
          .read(secretStoreProvider)
          .write(SecretKeys.llmApiKey(provider.id), key);
      final store = ref.read(tdayStoreProvider);
      final currentModel = store.llmConfig.cloudModel;
      final nextModel = (currentModel != null && currentModel.isNotEmpty)
          ? currentModel
          : (models.isNotEmpty ? models.first : provider.defaultModel);
      store.updateLlmConfig(
        store.llmConfig.copyWith(
          cloudProvider: provider.id,
          cloudModel: nextModel,
          hasApiKey: true,
        ),
      );
      _customModelController.text = nextModel;
      if (mounted) {
        setState(() {
          _fetchedModels = models;
          _isCustomModelInput = false;
          _statusMessage = '연결 성공! 모델 ${models.length}개를 불러왔습니다.';
          _statusIsError = false;
        });
      }
    } on CloudLlmException catch (e) {
      if (mounted) {
        setState(() {
          _statusMessage = e.message;
          _statusIsError = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _testingConnection = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(tdayStoreProvider.select((s) => s.llmConfig));
    final activeEngine = ref.read(llmRouterProvider).activeEngineLabel();
    final provider =
        CloudLlmProvider.fromId(config.cloudProvider) ??
        CloudLlmProvider.openai;

    Future.microtask(() => _loadKeyForProvider(provider));

    final selectedModel = (config.cloudModel?.trim().isNotEmpty ?? false)
        ? config.cloudModel!.trim()
        : provider.defaultModel;
    if (_customModelController.text.isEmpty) {
      _customModelController.text = selectedModel;
    }

    final mergedModels = <String>{
      ...provider.presetModels,
      ..._fetchedModels,
    }.toList(growable: false);
    final hasInList = mergedModels.contains(selectedModel);
    final dropdownOptions = <String>[
      ...mergedModels,
      if (!hasInList && !_isCustomModelInput) selectedModel,
    ];
    final dropdownValue = _isCustomModelInput
        ? _customModelSentinel
        : selectedModel;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.cloud_outlined),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  child: Text(
                    '클라우드 LLM (BYOK)',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Chip(label: Text('활성: $activeEngine')),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            DropdownButtonFormField<CloudLlmProvider>(
              initialValue: provider,
              decoration: const InputDecoration(
                labelText: '클라우드 제공자',
                border: OutlineInputBorder(),
              ),
              items: CloudLlmProvider.values
                  .map(
                    (p) =>
                        DropdownMenuItem(value: p, child: Text(p.displayName)),
                  )
                  .toList(growable: false),
              onChanged: (next) {
                if (next == null) return;
                _loadedProviderId = null;
                setState(() {
                  _fetchedModels = const [];
                  _isCustomModelInput = false;
                  _statusMessage = null;
                });
                ref
                    .read(tdayStoreProvider)
                    .updateLlmConfig(
                      config.copyWith(
                        cloudProvider: next.id,
                        cloudModel: next.defaultModel,
                      ),
                    );
                _customModelController.text = next.defaultModel;
              },
            ),
            const SizedBox(height: TdaySpace.s12),
            TextField(
              controller: _apiKeyController,
              obscureText: _obscureKey,
              decoration: InputDecoration(
                labelText: '${provider.displayName} API 키',
                hintText: 'sk-... 또는 API 키 입력',
                border: const OutlineInputBorder(),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: _obscureKey ? '키 표시' : '키 숨기기',
                      icon: Icon(
                        _obscureKey ? Icons.visibility : Icons.visibility_off,
                      ),
                      onPressed: () =>
                          setState(() => _obscureKey = !_obscureKey),
                    ),
                    IconButton(
                      tooltip: '키 삭제',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () {
                        _apiKeyController.clear();
                        _saveApiKey(provider);
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: TdaySpace.s8),
            Wrap(
              spacing: TdaySpace.s8,
              runSpacing: TdaySpace.s8,
              children: [
                FilledButton.tonal(
                  onPressed: () => _saveApiKey(provider),
                  child: const Text('키 저장'),
                ),
                FilledButton(
                  onPressed: _testingConnection
                      ? null
                      : () => _testConnection(provider),
                  child: Text(_testingConnection ? '연결 확인 중...' : '연결 테스트'),
                ),
              ],
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: TdaySpace.s8),
              Text(
                _statusMessage!,
                style: TextStyle(
                  color: _statusIsError
                      ? Theme.of(context).colorScheme.error
                      : Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
            const SizedBox(height: TdaySpace.s12),
            DropdownButtonFormField<String>(
              key: ValueKey(
                'byok_model_dropdown_${provider.id}_$dropdownValue',
              ),
              initialValue: dropdownValue,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: '모델 선택',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final m in dropdownOptions)
                  DropdownMenuItem(
                    value: m,
                    child: Text(m, overflow: TextOverflow.ellipsis),
                  ),
                const DropdownMenuItem(
                  value: _customModelSentinel,
                  child: Text('직접 입력...'),
                ),
              ],
              onChanged: (m) {
                if (m == null) return;
                if (m == _customModelSentinel) {
                  setState(() => _isCustomModelInput = true);
                  return;
                }
                setState(() => _isCustomModelInput = false);
                _customModelController.text = m;
                ref
                    .read(tdayStoreProvider)
                    .updateLlmConfig(config.copyWith(cloudModel: m));
              },
            ),
            if (_isCustomModelInput) ...[
              const SizedBox(height: TdaySpace.s12),
              TextField(
                controller: _customModelController,
                decoration: const InputDecoration(
                  labelText: '사용자 지정 모델 ID',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (value) {
                  final trimmed = value.trim();
                  if (trimmed.isEmpty) return;
                  ref
                      .read(tdayStoreProvider)
                      .updateLlmConfig(config.copyWith(cloudModel: trimmed));
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
