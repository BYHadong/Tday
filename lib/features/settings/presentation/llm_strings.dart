import '../../../core/platform/platform.dart';

/// User-facing Korean text of the LLM settings screen (SCR-012).
abstract final class LlmStrings {
  static const String title = 'PC 로컬 LLM & BYOK 설정';

  static const String hardwareTitle = '이 PC의 하드웨어';
  static const String hardwareDetecting = '하드웨어 감지 중...';
  static const String hardwareUnknown =
      '이 기기에서는 하드웨어를 감지할 수 없습니다. 로컬 LLM은 PC 앱에서 실행됩니다.';
  static const String unknownValue = '알 수 없음';
  static String recommendedTier(HardwareTier tier) =>
      '권장 등급: ${tierName(tier)}';

  static String tierName(HardwareTier tier) => switch (tier) {
    HardwareTier.lightCpu => '저사양 (CPU·소형 모델)',
    HardwareTier.midGpu => '중간 (GPU 6GB+ 또는 RAM 16GB+)',
    HardwareTier.highGpu => '고사양 (GPU 16GB+)',
  };

  static String hardwareSummary(HardwareProfile p) {
    final gpu = p.gpuName ?? unknownValue;
    final vram = p.vramMb == null ? '' : ' · VRAM ${_gb(p.vramMb!)}';
    final ram = p.ramMb == null ? unknownValue : _gb(p.ramMb!);
    return 'GPU: $gpu$vram\nRAM: $ram';
  }

  static String _gb(int mb) => '${(mb / 1024).round()}GB';

  static const String runtimeTitle = '로컬 런타임: Ollama';
  static const String checking = 'Ollama 연결 확인 중...';
  static String connected(int count) =>
      'Ollama 연결됨 (localhost:11434) · 설치된 모델 $count개';
  static const String notRunning =
      'Ollama가 실행 중이 아닙니다. ollama.com에서 Ollama를 설치하고 실행한 뒤 다시 확인하세요.';
  static const String recheck = '다시 확인';
  static const String installOllama = 'Ollama 설치 (ollama.com)';
  static const String testExtraction = '추출 테스트';
  static String activeModel(String tag) => '사용 중인 모델: $tag';
  static const String activeModelMissing =
      '사용 중인 모델이 설치돼 있지 않습니다. 아래에서 설치하거나 활성화하세요.';

  static const String modelsTitle = '추천 모델 (Apache 2.0)';
  static const String otherModels = '설치된 다른 모델';
  static const String recommendedBadge = '권장';
  static const String install = '설치';
  static const String installing = '설치 중';
  static const String installFailed = '설치 실패 · 다시 시도';
  static const String activate = '활성화';
  static const String active = '활성됨';
  static const String needsOllama = 'Ollama를 실행하면 모델을 설치할 수 있습니다.';

  static const String byokTitle = 'BYOK (외부 API 키 직접 입력)';
  static const String byokSubtitle =
      '저사양 PC용 선택 옵션 — 활성화 시 외부 데이터 전송 동의가 필요합니다.';
  static const String byokConsentTitle = '외부 API(BYOK) 데이터 전송 동의';
  static const String byokConsentBody =
      'BYOK를 활성화하면 AI 정리를 위해 아래 데이터가 외부 API 제공자로 전송됩니다:\n'
      '• 알림 원문 텍스트\n'
      '• 일과 및 한 줄 메모 텍스트\n\n'
      '로컬 전용 모드를 유지하려면 취소를 눌러주세요.';
  static const String byokAgree = '동의하고 활성화';
  static const String cancel = '취소';
}
