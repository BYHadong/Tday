<div align="center">
  <img src="./assets/icon/icon_rounded.png" alt="Tday App Icon" width="96" />

  <h1>Tday</h1>

  <p><strong>모바일·워치에서 가볍게 기록하고, PC에서 다중 신호 로컬 AI로 깊게 회고하는 프라이버시 퍼스트 라이프로그 워크스페이스</strong></p>
  <p><em>"Capture Light on Mobile &amp; Watch, Synthesize Deep on PC"</em></p>

  <p>
    <img src="https://img.shields.io/badge/Version-v0.2.8-0B7FC0?style=flat-square" alt="Version v0.2.8" />
    <img src="https://img.shields.io/badge/Flutter-3.50.x-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter 3.50.x" />
    <img src="https://img.shields.io/badge/Dart-%5E3.14.3-0175C2?style=flat-square&logo=dart&logoColor=white" alt="Dart ^3.14.3" />
    <img src="https://img.shields.io/badge/Platform-Android%20%7C%20Windows%20%7C%20Wear%20OS-334155?style=flat-square" alt="Platforms" />
    <img src="https://img.shields.io/badge/Privacy-100%25%20Local--First-10B981?style=flat-square" alt="100% Local-First" />
  </p>

  <p>
    <a href="#-앱-화면-미리보기">미리보기</a> ·
    <a href="#-핵심-차별점">핵심 차별점</a> ·
    <a href="#-주요-기능">주요 기능</a> ·
    <a href="#-아키텍처-및-데이터-흐름">아키텍처</a> ·
    <a href="#-기술-스택">기술 스택</a> ·
    <a href="#-실행-방법">실행 방법</a> ·
    <a href="#-테스트">테스트</a>
  </p>
</div>

---

## 📸 앱 화면 미리보기

<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./docs/screenshots/readme/desktop_dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="./docs/screenshots/readme/desktop_home.png" />
    <img src="./docs/screenshots/readme/desktop_home.png" alt="Tday 데스크톱 미리보기" width="92%" />
  </picture>
  <br />
  <sub>GitHub 라이트/다크 테마에 맞춰 자동 전환되는 데스크톱 화면 (1440×900)</sub>
</div>

### 다중 신호 텔레메트리 & AI 타임라인 (Round 5)

| PC 활동·전원 기록 (Windows) | 모바일 앱 사용·화면·권한 (Android) | AI 타임라인 자동 작성 (6신호 통합) |
| :---: | :---: | :---: |
| ![PC 활동·전원 기록](docs/screenshots/readme/desktop_settings_telemetry.png) | ![모바일 권한 및 자동 수집](docs/screenshots/readme/mobile_settings_telemetry.png) | ![AI 타임라인 자동 작성](docs/screenshots/readme/desktop_timeline_multisignal.png) |
| Event Log 전원 기록 · 5초 경량 트레이 감시 · 제외 `.exe` 관리 | `UsageStatsManager` · 미디어 재생 제목 · 3단계 수면 감지 | 모바일·PC·워치 음성·결제 반영 건수 투명 표시 |

### 데스크톱 (`1440×900`) & 태블릿 (`834×1194`)

| 홈 대시보드 | 타임라인 | 가계부 |
| :---: | :---: | :---: |
| ![데스크톱 홈](docs/screenshots/readme/desktop_home.png) | ![데스크톱 타임라인](docs/screenshots/readme/desktop_timeline.png) | ![데스크톱 가계부](docs/screenshots/readme/desktop_ledger.png) |
| 월간 예산·활동시간·AI 브리핑·오늘의 타임라인 | 분 단위 24시간 타임라인 및 자정 연결 일과 | KRW 정수 가계부·더치페이·구독·검토 큐 |

| 캘린더 | 3축 통계 | AI 회고 검색 |
| :---: | :---: | :---: |
| ![데스크톱 캘린더](docs/screenshots/readme/desktop_calendar.png) | ![데스크톱 통계](docs/screenshots/readme/desktop_stats.png) | ![데스크톱 AI 검색](docs/screenshots/readme/desktop_search.png) |
| 월간/주간 일정·할일·루틴 스트릭 | 시간×지출×루틴 누수 탐지 및 히트맵 | BM25+Vector RRF 하이브리드 검색 |

| 리포트 Export / Import | PC LAN 연동 | 태블릿 적응형 레일 (`834×1194`) |
| :---: | :---: | :---: |
| ![데스크톱 Export/Import](docs/screenshots/readme/desktop_export_import.png) | ![데스크톱 LAN 연동](docs/screenshots/readme/desktop_pairing.png) | ![태블릿 레일](docs/screenshots/readme/tablet_rail.png) |
| 4종 CSV·XLSX 가져오기 및 리포트 내보내기 | 사설망(`42817`) 모바일–PC 동기화 | 화면폭에 따른 `NavigationRail` 자동 전환 |

### 모바일 (`390×844`)

| 모바일 홈 | 3초 빠른 기록 | 캘린더 | 가계부 · 통계 | 모바일 다크 모드 |
| :---: | :---: | :---: | :---: | :---: |
| ![모바일 홈](docs/screenshots/readme/mobile_home.png) | ![모바일 빠른 기록](docs/screenshots/readme/mobile_quick_capture.png) | ![모바일 캘린더](docs/screenshots/readme/mobile_calendar.png) | ![모바일 가계부](docs/screenshots/readme/mobile_ledger.png) | ![모바일 다크 모드](docs/screenshots/readme/mobile_dark.png) |

---

## 🎯 개요

**Tday**는 외부 클라우드 서버 전송 **0%**·구독료 **$0**을 지향하는 **로컬 퍼스트 올인원 일과·가계부·캘린더·루틴·AI 회고 앱**입니다. Android 모바일, Wear OS 워치, Windows 데스크톱에서 각 기기의 시스템 기록과 음성·결제 알림을 프라이버시 안전하게 수집한 뒤, 사용자의 로컬 AI(Ollama) 또는 명시적 동의 기반 BYOK LLM으로 하루 타임라인을 자동 구성합니다.

## 📖 앱 상세 설명

Tday는 모바일의 기동성과 PC의 분석력을 결합합니다.
- **Android**: 앱이 종료되어 있어도 OS에 남는 `UsageStatsManager` 기록(앱 사용, 화면 켜짐/꺼짐, 잠금 해제, 부팅/종료), `NotificationListenerService` 기반 결제 알림 및 활성 미디어 재생 제목(YouTube, Spotify, Melon 등), 저전력 체류 위치(100m · 15분+), 3단계 수면 감지를 수집합니다.
- **Wear OS (`Tday-wear-v0.1.1`)**: 2단계 VAD 음성 수집 후 폰으로 안전하게 전송하고, SHA-256 무결성 검증 ACK 수신 즉시 워치 내 암호화 파일을 삭제합니다. 폰↔워치 3상태 VAD 바통 패스로 배터리를 절약합니다.
- **Windows PC**: 관리자 권한 없이 `System` Event Log(`EvtQuery`)로 PC 켜짐/종료/절전 이력을 소급 복원하고, 경량 Win32 시스템 트레이(`Shell_NotifyIconW`)가 5초 주기로 활성 창·`Win+L` 잠금·AFK(`5분+`) 및 Core Audio 재생 여부를 감지합니다. 브라우저 제목(Chrome/Edge/Whale/Brave) 보조 수집은 **기본 OFF(선택형)**이며 임시 복사본에서 URL 없이 **제목만** 읽기 전용으로 추출합니다.
- **다중 신호 융합 & 사용자 우선권**: 수집된 모든 세션은 `TelemetrySessionCoalescer`에서 `<20초` 노이즈 제거, `<=2분` 병합, 비밀번호 관리자/금융/시크릿 모드/토큰/카드·계좌번호 마스킹을 거친 뒤 `TimelineAiGenerator`에 전달됩니다. AI는 30분~3시간 단위 매크로 블록으로 하루를 요약하되, 사용자가 직접 수정한 일과(`SourceVersion.userEdited` 등)는 절대 덮어쓰지 않습니다.

## ✨ 핵심 차별점

- **100% 로컬 퍼스트 암호화 볼트**: Android `KeyStore` (`AES-256-GCM`) 및 Windows `DPAPI` 기반으로 모든 데이터를 기기 내부에만 보관합니다.
- **사용자 수정본 우선 보호 (`SourceVersion`)**: AI 초안 재생성이나 LAN/Drive 동기화 병합 시에도 사용자가 수정한 일과·지출·일기는 항상 보존됩니다.
- **프라이버시 중심 텔레메트리 마스킹**: 키보드 입력은 절대 수집하지 않으며, 비밀번호 앱·은행·시크릿 창·URL 쿼리·카드/주민/계좌번호·API 키를 저장 전 자동 제거합니다.
- **투명한 변경 이력 & 1초 비스택 토스트**: 주요 변경 사항을 `ChangeLog`로 추적해 즉시 되돌리기(Undo)를 지원하고, 모든 알림 토스트는 겹치지 않고 1초 후 자동 닫힙니다.
- **크로스 플랫폼 동기화**: 사설망(RFC1918) LAN `/sync` (`포트 42817`) 및 선택형 Google Drive 실시간 동기화를 통해 모바일·PC 기록이 하나로 합쳐집니다.

## 🧩 주요 기능

| 코드 | 영역 | 주요 내용 | 상태 |
| :--- | :--- | :--- | :---: |
| **F-01** | **일과 & 다중 신호 AI 타임라인** | 분 단위 24시간 타임라인, 자정 연결 분할, 1:N 결제 연결, 6신호 매크로 블록 자동 작성, 사용자 블록 보호 | ✅ |
| **F-02** | **가계부·예산·구독** | KRW 정수 연산, 더치페이·부분환불·취소, 결제 알림 정밀 파싱·구독 자동 매칭, 저신뢰 검토 큐, 중복 병합, 카드 명세서(`.xlsx`/`.xls`/`.csv`) 및 온디바이스 앱 스크린샷 OCR 가져오기 | ✅ |
| **F-03** | **캘린더·할일·루틴** | 월간/주간 뷰, 프로필 선택 필터 다이얼로그, 반복 루틴 스트릭, AI 예약 초안 승인 및 일과 전환 | ✅ |
| **F-04** | **3축 통계 & 하이브리드 AI 검색** | 시간×지출×루틴 누수 탐지, 요일×시간 히트맵, `BM25 + Vector RRF` 검색, CSV·XLSX Import 및 MD/CSV/HTML Export | ✅ |
| **F-05** | **시스템 텔레메트리 & 경량 트레이** | Android `UsageStatsManager`·미디어 수집, Windows Event Log·5초 활성창/AFK/오디오 감지, 닫기 시 트레이 최소화, `--minimized` 자동 실행, opt-in 브라우저 제목 수집 | ✅ |
| **F-06** | **보안·백업·연동·워치** | PIN 잠금(스택 보존), AES-256-GCM 암호화 백업·복원, 2단계 영구 삭제, Ollama/BYOK LLM, Google Calendar/Tasks/Drive·OneDrive, Wear OS 컴패니언 | ✅ |

## 🔄 아키텍처 및 데이터 흐름

```mermaid
flowchart LR
    M["Android (UsageStats / Media / Payment / GPS / Sleep)"] --> C["TelemetrySessionCoalescer (Filter / Merge / Redact)"]
    W["Wear OS (2-Stage VAD Opus / SHA-256 ACK)"] --> M
    P["Windows PC (EventLog / 5s Focus & AFK / Core Audio / Opt-in Titles)"] --> C
    C --> S["TdayStore (Encrypted Local Vault)"]
    S <--> SYNC["LAN Sync (Port 42817) & Drive Live Sync"]
    S --> AI["TimelineAiGenerator (6-Signal Fusion + Ollama / BYOK)"]
    AI --> UI["Adaptive Flutter UI (Mobile / Foldable / Desktop)"]
```

1. **수집 (Collect)**: Android OS 기록·알림·미디어·수면, Wear OS 음성, Windows 전원 로그·경량 트레이 활동 기록이 각 기기에서 수집됩니다.
2. **정제 및 보호 (Coalesce & Redact)**: `<20초` 잡음을 제거하고 `<=2분` 간격 동일 앱 세션을 병합하며, 민감 제목·토큰·식별번호를 저장 전에 마스킹합니다.
3. **저장 및 동기화 (Vault & Sync)**: 기기별 하드웨어 보호 저장소(`KeyStore` / `DPAPI`)에 저장되고, LAN `42817` 또는 Google Drive를 통해 모바일 세션이 PC로 멱등 병합됩니다.
4. **융합 및 보호 (Synthesize & Protect)**: `TimelineAiGenerator`가 6개 신호를 30분~3시간 단위 매크로 블록으로 구성하되, 기존 사용자 수정 블록과 겹치는 구간은 건너뜁니다.

## 🛠 기술 스택

| 계층 | 기술 | 버전 | 역할 |
| :--- | :--- | :--- | :--- |
| **UI 프레임워크** | Flutter / `material_ui` | `3.50.x` / `^1.1.0` | Android · Windows 적응형 3단 셸 및 Sky + Pastel 디자인 시스템 |
| **언어** | Dart | `^3.14.3` | 크로스 플랫폼 비즈니스 로직 및 순수 Dart 파서/RAG |
| **상태 관리** | `flutter_riverpod` | `^3.5.0` | `TdayStore` 반응형 상태 및 서비스 DI |
| **라우팅** | `go_router` | `^18.2.0` | 딥링크, 적응형 셸 라우팅, PIN 잠금 오버레이 |
| **보안·암호화** | `flutter_secure_storage`, `crypto` | `^11.2.0` / `^3.0.8` | AES-256-GCM 볼트, 시크릿 관리, 결정적 ID 해시 |
| **외부 연동** | `google_sign_in`, `flutter_web_auth_2`, `http` | `^7.0.0` / `^4.1.0` / `^1.7.0` | Google Workspace·OneDrive·Ollama·BYOK HTTP 통신 |
| **미디어·스캐너** | `qr_flutter`, `mobile_scanner`, `image_picker`, `file_picker` | `^4.1.0` / `^7.5.1` / `^1.2.4` / `^13.6.3` | LAN 페어링 QR, 사진 첨부, 백업/엑셀 파일 선택 |
| **Android 네이티브** | Kotlin (`UsageStatsManager`, `NotificationListener`, `KeyStore`) | AGP 9+ | 앱 사용·화면·전원·미디어·결제 수집 및 암호화 SQLite |
| **Windows 네이티브** | Win32 C++ (`wevtapi`, `wtsapi32`, `Core Audio`, `Shell_NotifyIconW`, `winsqlite3.dll`) | MSVC `/W4 /WX` | 전원 로그 소급 조회, 경량 트레이, DPAPI, 임시 복사본 제목 읽기 |
| **테스트·품질** | `flutter_test`, `flutter_lints`, `integration_test` | `^6.0.0` | 단위·위젯·반응형·통합 테스트 및 정적 분석 |

## 🖥 프론트엔드 구현

- **적응형 3단 셸 (`TdayShell`)**: Mobile (`< 600px`: 5탭 `NavigationBar`), Tablet (`600~1023px`: `NavigationRail`), Desktop (`>= 1024px`: 좌측 고정 `NavigationDrawer`)
- **디자인 토큰 (`lib/theme/`)**: `TdayTheme`, `TdaySpace`, `TdayRadius`, `context.tdayColors`, 고정폭 숫자(`tabularFigures`)
- **주요 폴더 구조**:

```text
Tday/lib/
├── app/         # 진입점(TdayApp), GoRouter(tday_router.dart), 적응형 셸, PIN 잠금
├── core/        # 도메인 모델(telemetry_models.dart 등), TdayStore, 동기화, 코얼레서, 플랫폼 브릿지
├── features/    # home, timeline, ledger, calendar, insights, search, pairing, settings, integrations
└── theme/       # Material 3 Sky + Pastel 컬러·타이포그래피·간격 토큰
```

- **핵심 화면 (`SCR-001` ~ `SCR-013`)**: 홈(`SCR-001`), 캘린더(`SCR-002`), 작성·타임라인(`SCR-003`), 가계부(`SCR-004`), 통계(`SCR-005`), AI 검색(`SCR-006`), 설정(`SCR-007`), 카테고리(`SCR-008`), PC LAN 연동(`SCR-009`), PC 로컬 LLM & BYOK(`SCR-010`), Export/Import(`SCR-011`), 온보딩/PIN(`SCR-012`), 계정 연동(`SCR-013`)

## ⚙️ 네이티브 수집기·로컬 저장소·동기화 구현

```text
Tday/
├── android/app/src/main/kotlin/com/byhadong/tday/
│   ├── MainActivity.kt                    # MethodChannel (storage, collector, usage, sleep, voice)
│   ├── TdayUsageStatsCollector.kt         # UsageStatsManager 소급 조회 (앱·화면·전원)
│   ├── TdayNotificationListenerService.kt # 결제 알림 + 진행 중 미디어 재생 제목 큐잉
│   └── TdaySleepDetector.kt               # Health Connect / Sleep API / 화면 꺼짐 추정
└── windows/runner/
    ├── pc_activity_collector.h/.cpp       # EventLog, 5초 활성창/AFK/오디오, 트레이, winsqlite3 헬퍼
    ├── flutter_window.h/.cpp              # MethodChannel 등록, WM_CLOSE 트레이 최소화
    └── main.cpp                           # --minimized 시작 인자 처리
```

- **MethodChannel 계약**: `com.byhadong.tday/storage`, `com.byhadong.tday/collector` (Android), `com.byhadong.tday/pc_collector` (Windows)
- **로컬 동기화**: LAN `/sync` (`포트 42817`, RFC1918 `LanHostGuard`) 및 Google Drive `tday-live-sync-v1.json`에서 `deviceActivitySessions`를 `(id, updatedAtUtc)` 기준으로 멱등 병합합니다.

## 🚀 실행 방법

### 일반 사용자 설치 (GitHub Releases)

- **Android (`Tday-android-v0.2.8.apk`)**: APK 설치 후 `설정 → 모바일 권한 및 자동 수집`에서 알림 접근·위치·**사용정보 접근 권한 허용**을 활성화하세요.
- **Wear OS (`Tday-wear-v0.1.2.apk`)**: 워치 무선 디버깅 연결 후 `adb -s <워치_IP>:<포트> install Tday-wear-v0.1.2.apk`로 설치합니다.
- **Windows 설치 파일 (`Tday-windows-setup-v0.2.8.exe`, 권장)**: 이전 버전을 자동 감지·정리한 뒤 바탕화면·시작 메뉴 바로가기와 **Windows 시작 시 백그라운드(트레이) 자동 실행**을 한 번에 설정합니다. (로컬 데이터 `%APPDATA%\Tday` 보존)
- **Windows 포터블 (`Tday-windows-v0.2.8.zip`)**: 전체 압축 해제 후 `tday.exe`를 실행합니다 (`flutter_windows.dll`, `data\` 폴더와 반드시 같은 위치 유지).

### 개발자 소스 실행 (`< 3분` 퀵스타트)

```powershell
# 1. 저장소 이동 및 의존성 설치
cd d:\project\tday\Tday
flutter pub get

# 2. Windows 데스크톱 실행
flutter run -d windows

# 3. Android 디버그 설치 (기존 앱 삭제 후 재설치)
adb uninstall com.byhadong.tday
flutter run -d android

# 4. 릴리즈 빌드
flutter build windows --release
flutter build apk --release
```

## 🧪 테스트

```powershell
# 코드 포맷 검사
dart format --output=none --set-exit-if-changed lib test integration_test

# 정적 분석 (infos 포함 엄격 검사)
dart analyze --fatal-infos lib test

# 전체 단위·위젯·QA 매트릭스 테스트 (344개 테스트)
flutter test

# 네이티브 디버그 빌드 확인
flutter build windows --debug
flutter build apk --debug
```

---

<details>
<summary><strong>문제 해결 (Troubleshooting)</strong></summary>

- **Android 13+ 알림/사용정보 접근이 비활성화되어 있어요**: 사이드로드 APK는 `설정 → 애플리케이션 → Tday → 우측 상단 ⋮ → 제한된 설정 허용`을 먼저 켜야 알림 접근과 사용정보 접근 권한을 허용할 수 있습니다.
- **Windows 창을 닫았는데 프로세스가 남아 있어요**: 기본값으로 `닫기(X) 시 시스템 트레이로 최소화`가 켜져 있어 백그라운드 기록을 유지합니다. 완전 종료하려면 우측 하단 작업표시줄 트레이 아이콘 우클릭 → `완전 종료`를 선택하세요.
- **Windows SmartScreen 경고**: 서명되지 않은 로컬 배포 zip 실행 시 `추가 정보 → 실행`으로 실행할 수 있습니다.
- **브라우저 제목이 AI 타임라인에 반영되지 않아요**: `설정 → PC 활동·전원 기록 → 브라우저 페이지·유튜브 제목 보조 수집 (선택)`은 프라이버시 보호를 위해 **기본 OFF**입니다. 원할 때만 직접 켜 주세요.

</details>

<details>
<summary><strong>프라이버시 & 데이터 주권</strong></summary>

- 키보드 입력(키로깅), 브라우저 URL/쿼리 문자열, 시크릿/InPrivate 창 기록은 **절대 수집하거나 저장하지 않습니다.**
- 비밀번호 관리자(`Bitwarden`, `1Password`, `KeePass`, OTP 등), 금융·은행 앱 제목, 카드/주민등록/계좌번호, API 키는 `TelemetrySessionCoalescer`에서 자동 마스킹됩니다.
- 모든 LLM 호출은 로컬 Ollama(`127.0.0.1:11434`)가 기본이며, 외부 API(BYOK)는 사용자의 명시적 동의 및 API 키 입력 시에만 동작합니다.

</details>

## 📄 라이선스 & 기여

- **개발 브랜치**: `dev` (모든 기능·수정 PR은 `dev` 브랜치 기준)
- **추가 문서**: [연동 설정 가이드](docs/INTEGRATIONS_SETUP.md) · [개발 가이드](DEV_README.md) · [스크린샷 폴더](docs/screenshots/readme/)
- **라이선스**: 이 저장소는 개인 프로젝트(`publish_to: 'none'`)로 관리됩니다. 별도 `LICENSE` 파일이 추가되기 전까지 모든 권리는 작성자에게 있습니다.
