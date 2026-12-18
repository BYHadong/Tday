import 'local_llm_service.dart';

/// What the PC has for running a local LLM. Unknown values are `null`.
class HardwareProfile {
  const HardwareProfile({this.gpuName, this.vramMb, this.ramMb});

  final String? gpuName;
  final int? vramMb;
  final int? ramMb;

  static const int _highVramMb = 16 * 1024;
  static const int _midVramMb = 6 * 1024;
  static const int _midRamMb = 16 * 1024;

  /// Tier used to recommend a model size.
  ///
  /// Dedicated VRAM decides when known; without it (no NVIDIA tools, Apple
  /// silicon with unified memory) 16 GB+ RAM counts as mid-tier.
  HardwareTier get tier {
    final vram = vramMb;
    if (vram != null) {
      if (vram >= _highVramMb) return HardwareTier.highGpu;
      if (vram >= _midVramMb) return HardwareTier.midGpu;
      return HardwareTier.lightCpu;
    }
    final ram = ramMb;
    if (ram != null && ram >= _midRamMb) return HardwareTier.midGpu;
    return HardwareTier.lightCpu;
  }
}

/// One progress line of an Ollama model download (`POST /api/pull`).
class LlmPullProgress {
  const LlmPullProgress({required this.status, this.completed, this.total});

  final String status;
  final int? completed;
  final int? total;

  /// 0..1 when the current layer reports sizes, otherwise `null`.
  double? get fraction {
    final done = completed;
    final all = total;
    if (done == null || all == null || all <= 0) return null;
    return (done / all).clamp(0, 1).toDouble();
  }

  bool get isSuccess => status == 'success';

  /// Parses one NDJSON line from Ollama; throws [LocalLlmException] on an
  /// error line.
  factory LlmPullProgress.fromJson(Map<String, Object?> json) {
    final error = json['error'];
    if (error is String && error.isNotEmpty) {
      throw LocalLlmException(error);
    }
    final status = json['status'];
    final completed = json['completed'];
    final total = json['total'];
    return LlmPullProgress(
      status: status is String ? status : '',
      completed: completed is int ? completed : null,
      total: total is int ? total : null,
    );
  }
}

/// A model Tday recommends, as an Ollama tag plus display text.
class RecommendedLlmModel {
  const RecommendedLlmModel({
    required this.tag,
    required this.label,
    required this.sizeLabel,
    required this.tier,
  });

  final String tag;
  final String label;
  final String sizeLabel;
  final HardwareTier tier;
}

/// Apache-2.0 models offered in the model wizard (SCR-012).
const List<RecommendedLlmModel> kRecommendedLlmModels = [
  RecommendedLlmModel(
    tag: 'gemma4:e2b',
    label: 'Gemma 4 (E2B)',
    sizeLabel: 'Apache 2.0 · 2.1GB',
    tier: HardwareTier.lightCpu,
  ),
  RecommendedLlmModel(
    tag: 'qwen3.5:4b',
    label: 'Qwen 3.5 (4B)',
    sizeLabel: 'Apache 2.0 · 2.8GB',
    tier: HardwareTier.lightCpu,
  ),
  RecommendedLlmModel(
    tag: 'gemma4:e4b',
    label: 'Gemma 4 (E4B)',
    sizeLabel: 'Apache 2.0 · 4.2GB',
    tier: HardwareTier.midGpu,
  ),
  RecommendedLlmModel(
    tag: 'qwen3.5:9b',
    label: 'Qwen 3.5 (9B)',
    sizeLabel: 'Apache 2.0 · 5.6GB',
    tier: HardwareTier.midGpu,
  ),
  RecommendedLlmModel(
    tag: 'gemma4:26b',
    label: 'Gemma 4 (26B MoE)',
    sizeLabel: 'Apache 2.0 · 14.8GB',
    tier: HardwareTier.highGpu,
  ),
  RecommendedLlmModel(
    tag: 'qwen3.8:27b',
    label: 'Qwen 3.8 (27B)',
    sizeLabel: 'Apache 2.0 · 16.2GB',
    tier: HardwareTier.highGpu,
  ),
];

/// Whether an installed Ollama model name (`qwen3.5:9b`, or `name` meaning
/// `name:latest`) is the model [tag].
bool ollamaTagMatches(String installed, String tag) {
  String norm(String t) => t.contains(':') ? t : '$t:latest';
  return norm(installed.trim().toLowerCase()) == norm(tag.toLowerCase());
}
