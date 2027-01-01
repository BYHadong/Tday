import '../../../core/platform/platform.dart';
import '../data/lan_client_controller.dart';

/// User-facing Korean text of the pairing feature (SCR-002).
abstract final class PairingStrings {
  static const String title = 'PC 연결 및 동기화';

  // Hub (PC)
  static const String hubTitle = 'Tday PC 허브 - 기기 연결';
  static const String hubGuide =
      '휴대폰 Tday 앱의 설정 → 기기 페어링에서 "PC QR 스캔하기"를 눌러 이 QR을 스캔하세요.';
  static const String hubStarting = 'PC 허브를 시작하는 중...';
  static const String hubFailed = 'PC 허브를 시작하지 못했습니다.';
  static const String hubWebPreview =
      '웹 미리보기에서는 PC 허브를 실행할 수 없습니다. Windows 앱에서 열어 주세요.';
  static const String hubNoAddress =
      '이 PC의 Wi-Fi/LAN 주소를 찾지 못했습니다. 휴대폰과 같은 공유기에 연결돼 있는지 확인하세요.';
  static const String retry = '다시 시도';
  static const String refreshAddresses = '주소 새로고침';
  static const String newCode = '새 QR 만들기';
  static const String pairingCode = '페어링 코드';
  static const String address = 'PC 주소';
  static const String firewallHint =
      'Windows 방화벽 창이 뜨면 "개인 네트워크"에서 Tday를 허용해 주세요.';
  static const String firewallBlockedTitle =
      'Windows 방화벽이 현재 로컬 네트워크(Wi-Fi · 유선 LAN) 연결을 차단 중입니다';
  static String firewallBlockedBody(String profile) => profile.isEmpty
      ? '개인/공용 네트워크에서 휴대폰 연결이 차단되어 있습니다. 아래 버튼으로 방화벽을 허용해 주세요.'
      : '현재 네트워크($profile)에서 휴대폰 연결이 차단되어 있습니다. 아래 버튼으로 방화벽을 허용해 주세요.';
  static const String allowFirewall = 'Windows 방화벽 허용하기';
  static const String firewallAllowedSuccess = 'Windows 방화벽에서 Tday 연결을 허용했습니다.';
  static const String firewallAllowedFailed =
      '방화벽 허용이 취소되었거나 실패했습니다. 관리자 권한 승인 후 다시 시도해 주세요.';
  static const String qrSemantics = '페어링 QR 코드';
  static const String connectedDevices = '연결된 기기';
  static const String noDevices = '아직 연결된 휴대폰이 없습니다';
  static const String disconnect = '해제';
  static const String neverSynced = '동기화 기록 없음';

  // Client (phone)
  static const String clientTitle = 'PC 연결';
  static const String notPaired = '연결된 PC가 없습니다';
  static const String notPairedGuide =
      'PC에서 Tday 앱을 열고 설정 → 기기 페어링 화면의 QR을 스캔하세요. PC(유선 LAN 또는 Wi-Fi)와 휴대폰(Wi-Fi)이 같은 공유기에 연결되어 있어야 합니다.';
  static const String scanQr = 'PC QR 스캔하기';
  static const String rescanQr = 'QR 다시 스캔';
  static const String manualEntry = 'IP·코드 직접 입력';
  static const String syncNow = '지금 LAN 동기화';
  static const String syncing = '동기화 중...';
  static const String pairing = '연결 중...';
  static const String syncTitle = '동기화 상태';
  static const String connected = '연결됨';
  static const String offline = '연결 안 됨';
  static String queue(int count) => '대기 큐: $count건';
  static String lastSynced(String label) => '마지막 동기화: $label';

  // Manual dialog
  static const String manualTitle = 'PC 직접 연결';
  static const String manualAddressLabel = 'PC 주소 (예: 192.168.0.12:42817)';
  static const String manualCodeLabel = '페어링 코드 6자리';
  static const String manualGuide =
      'PC 페어링 화면의 QR 아래에 표시된 주소와 코드를 입력하세요. tday://pair 링크를 붙여 넣어도 됩니다.';
  static const String cancel = '취소';
  static const String connect = '연결';
  static const String errorEmptyAddress = 'PC 주소를 입력하세요.';
  static const String errorPort = '올바른 host:port 형식이 아닙니다.';
  static const String errorNotLan =
      '같은 공유기(Wi-Fi · 유선 LAN)의 사설 IP(192.168.x.x 등)만 연결할 수 있습니다.';
  static const String errorCode = '6자리 숫자 코드를 입력하세요.';
  static const String errorBadQr = 'Tday 페어링 QR이 아닙니다.';

  // Scanner
  static const String scanTitle = 'PC QR 스캔';
  static const String scanGuide = 'PC 화면의 Tday 페어링 QR을 사각형 안에 맞춰 주세요.';
  static const String cameraError =
      '카메라를 열 수 없습니다. 설정에서 Tday의 카메라 권한을 허용해 주세요.';

  // Diagnostics
  static const String diagnosticsTitle = 'LAN 연결 진단 가이드';
  static const String diagnosticsAp =
      '• AP Isolation: 공유기 설정에서 기기 간 통신 차단을 해제하세요.';
  static const String diagnosticsVpn = '• VPN: 로컬 LAN 동기화 시 VPN을 일시 중지하세요.';
  static String diagnosticsFirewall(int port) =>
      '• 방화벽: 개인 네트워크에서 Tday 전용 포트 $port을 허용하세요.';
  static const String diagnosticsBannerTitle = '공용 Wi-Fi / VPN / 방화벽 감지됨';
  static String diagnosticsBannerBody(int port) =>
      'AP Isolation 또는 방화벽이 포트 $port을 차단할 수 있습니다.';
  static const String openGuide = '해결 가이드';
  static const String ok = '확인';

  /// Message for the result of a pairing or sync attempt.
  static String outcome(LanClientOutcome outcome) => switch (outcome) {
    LanPaired(:final hubName) => '$hubName PC와 연결되었습니다.',
    LanSynced(:final received) =>
      received > 0 ? '동기화 완료 · PC에서 $received건을 받았습니다.' : '동기화 완료',
    LanNoHub() => '연결된 PC가 없습니다. 먼저 PC QR을 스캔해 주세요.',
    LanFailed(:final kind) => failure(kind),
  };

  /// Message for a LAN failure.
  static String failure(LanFailureKind kind) => switch (kind) {
    LanFailureKind.unreachable => 'PC에 연결할 수 없습니다. PC에서 Tday가 켜져 있고 같은 공유기(유선 LAN · Wi-Fi)인지, 방화벽이 막고 있지 않은지 확인하세요.',
    LanFailureKind.pairingRejected =>
      '페어링 코드가 맞지 않거나 만료되었습니다. PC 화면의 새 QR을 다시 스캔해 주세요.',
    LanFailureKind.unauthorized => 'PC에서 이 휴대폰의 연결이 해제되었습니다. QR을 다시 스캔해 주세요.',
    LanFailureKind.badResponse => 'PC의 응답을 처리하지 못했습니다. 잠시 후 다시 시도해 주세요.',
    LanFailureKind.unsupported => '이 환경(웹 미리보기)에서는 LAN 연결을 지원하지 않습니다.',
  };

  /// "방금 전", "5분 전", "3시간 전", "2일 전" or [neverSynced].
  static String syncedAgo(DateTime? syncedUtc, DateTime nowUtc) {
    if (syncedUtc == null) return neverSynced;
    final diff = nowUtc.difference(syncedUtc);
    if (diff.inMinutes < 1) return '방금 전';
    if (diff.inHours < 1) return '${diff.inMinutes}분 전';
    if (diff.inDays < 1) return '${diff.inHours}시간 전';
    return '${diff.inDays}일 전';
  }
}
