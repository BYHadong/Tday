# Tday 워치 음성·GPS·알림 기반 00~24시 자동 일기 및 로컬 검색 기획서 (v2.1)

> **문서 정보**
> - **버전**: `v2.0` (초안 `v1.0`: 2026-12-22 / 코드베이스·OS 제약 교차 점검 개정 `v2.0`: 2026-12-24)
> - **대상 앱**: Tday (Android 모바일 + Windows 데스크톱 허브 + Wear OS 워치)
> - **연계 문서**: [PROJECT_PLAN.md](PROJECT_PLAN.md) (v2.2), [SCREEN_SPEC.md](SCREEN_SPEC.md) (v2.1)
> - **기준 코드**: `lib/` (Flutter/Dart) 및 `android/app/src/main/kotlin/com/byhadong/tday/` (Android 네이티브)
> - **상태**: 구현 전 상세 설계 문서

---

## 0. v1.0 → v2.0 기획 점검 및 개정 요약

v1.0 초안을 실제 Tday 코드베이스(`PaymentNotificationParser`, `collected_data_ingest.dart`, `GoogleDriveLiveSyncTarget`, `DiaryGenerator`, `TdayLocationDwellTracker.kt`, `TdayRoute`) 및 Wear OS / Android 14~16 / Windows 제약 조건과 교차 점검한 결과, 아래 8개 영역을 v2.0에서 수정·구체화했습니다.

| 점검 영역 | v1.0의 한계 및 누락 사항 | v2.0 점검 및 개선 내용 |
| :--- | :--- | :--- |
| **1. 최신 코드베이스 정합성** | 기존 구현된 결제 파서·중복 제거·Google Drive 라이브 동기화·일기 생성기와의 연결 고리 미흡 | `PaymentNotificationParser`(4단계 한국어 파서, `com.samsung.android.samsungpay.gear` 포함), `collected_data_ingest.dart`(3분 교차 앱 중복 제거·취소 매칭), `GoogleDriveLiveSyncTarget`(`tday-live-sync-v1.json`), `DiaryGenerator`, `TdayLocationDwellTracker.kt`, `TdayRoute`와 직접 연결 |
| **2. 데이터 모델·Enum 규칙 통일** | 모호한 대문자 상수(`USER_EDITED`, `ONE_TAP`) 혼용 | 실제 Dart 코드 컨벤션(`SourceVersion.aiDraft` / `userEdited` / `manual`, `VoiceCaptureMode.oneTap` / `session` / `vad`, `PaymentLog.lowConfidenceReview`, `PaymentLog.effectiveAmount`)으로 통일 |
| **3. Wear OS 패키지·OS 제약 반영** | `EncryptedFile`(deprecated) 전제, Android 14+ 백그라운드 마이크 FGS 제한 및 `Wearable Data Layer` 패키지 일치 조건 누락 | `:app`·`:wear` 동일 `applicationId` (`com.byhadong.tday`) 및 동일 서명 키 필수화; 사용자 명시 트리거 기반 마이크 FGS 준수; `AndroidKeyStore` (`AES/GCM/NoPadding`) + **60초 롤링 마이크로 청크**로 전환("최근 5분 삭제" = 직전 5개 청크 + 연쇄 tombstone 파기) |
| **4. 이중 동기화 경로 완성** | Google Drive를 단방향 백업으로만 취급하여 외출·공용 Wi-Fi 환경의 PC 전달 경로 미비 | 1순위 **PC LAN(`:42817`)** + 2순위 **Opt-in Google Drive(`tday-live-sync-v1.json` + 클라이언트 암호화 `audio_inbox/*.opus.enc`)** 이중 경로 구축 및 PC 처리 후 Drive 오디오 자동 정리(15 GB 보호) |
| **5. 위치 수집 프라이버시 & 스레드 안전** | 현행 `TdayLocationDwellTracker.kt`의 `Geocoder` 네트워크 호출 가능성 및 `TdayNotificationListenerService.kt` 평문 `SharedPreferences` 적재 미반영 | `onNotificationPosted` 메인 바인더 스레드 블로킹 없는 비동기 위치 스냅샷, **오프라인 우선 장소 해석**(사용자 장소 → 오프라인 행정동 → 좌표, OS `Geocoder` opt-in), 네이티브 수집 큐 암호화 적용 |
| **6. PC 로컬 STT & 환각 방어** | `faster-whisper` 병기(Python 환경 의존성) 및 한국어 무음 환각 문제 미다룸 | 단일 바이너리 기반 `whisper.cpp` 로컬 HTTP 서버(`whisper-server.exe`, `127.0.0.1:42818`) 기본 채택 + Silero VAD 사전 분할 + `no_speech_prob` / `compression_ratio` / 한국어 상투어 환각 필터링 |
| **7. `DiaryGenerator` 결함 & 지각 청크** | 현행 `DiaryGenerator.buildDaySummary()`의 자정 분할 누락·`p.amount` 단순 합산·비시간순 나열 미지적 | `time_split.dart` 자정 분할 및 `effectiveAmount` 반영 + 00~24시 시간순 이벤트 그래프(Map-Reduce 요약) + `sourceFingerprint` 기반 지각 청크 자동 재합성/병합 제안 |
| **8. 볼트 비대화 방지 3계층 저장소** | 단일 JSON 볼트(`vault.tdaydb`)에 전사문·임베딩·오디오 메타를 모두 적재 시 `32 MB` `/sync` 한도 초과 및 성능 저하 위험 | **메인 볼트(`vault.tdaydb`) / 월별 전사·임베딩 파티션(`transcripts/yyyy-MM.tdaytr`) / 암호화 오디오 폴더(`audio_vault/yyyy-MM/`)** 3계층 분리 및 증분 `RagChunk` 캐시 도입 |

---

## 1. 프로젝트 개요 및 설계 원칙

### 한 줄 정의
> **“Wear OS 워치로 하루의 음성을 60초 단위 암호화 청크로 가볍게 수집해 스마트폰에 저장하고, 동일 Wi-Fi에서는 PC LAN 동기화(`:42817`), 외출 시에는 선택적(opt-in) Google Drive 암호화 릴레이를 통해 PC 허브로 전달한 뒤, PC 로컬 AI(`whisper-server` + `Ollama`)가 GPS·4단계 결제 알림 파싱 결과와 융합해 00:00~24:00 자동 일기를 작성하고 로컬 하이브리드 검색까지 제공하는 프라이버시 퍼스트 멀티모달 라이프로그 시스템”**

### 4대 핵심 설계 원칙
1. **Capture Light on Watch & Phone, Synthesize Deep on PC**: 워치와 폰은 배터리와 발열 보호를 위해 무거운 STT·LLM 추론을 수행하지 않고, 압축 오디오·알림 원문·저전력 위치 스냅샷만 수집합니다.
2. **100% Local-First + Opt-in E2EE Cloud Relay**: 기본 경로는 사설망 LAN 동기화(`LanHostGuard` + 기기별 Bearer 토큰)와 PC 로컬 처리입니다. Google Drive 릴레이·백업 및 외부 BYOK LLM은 사용자의 명시적 동의(opt-in) 없이는 동작하지 않으며, 오디오를 Drive로 보낼 때도 클라이언트 측 `AES-256-GCM` 종단간 암호화를 거칩니다.
3. **SourceVersion & ChangeLog 기반 사용자 주권**: AI가 생성한 일기(`DailyDiary.isUserEdited == true`)나 가계부·일과(`SourceVersion.userEdited`)는 재분석·지각 동기화 시에도 절대 덮어쓰지 않고, 변경 이력(`ChangeLog`)으로 언제든 되돌릴 수 있습니다.
4. **Privacy-by-Design 하드웨어·법적 안전장치**: 24시간 무조건 상시 녹음의 배터리·통신비밀보호법 리스크를 차단하기 위해 **사용자 명시 트리거 기반 녹음(원탭·세션·VAD)**, **상시 녹음 인디케이터**, **원탭 Mute**, **최근 5분 연쇄 즉시 삭제**, **원본 오디오 자동 파기**를 기본 설계에 내장합니다.

### 명시적 비목표 (Out of Scope)
- **24시간 무음 포함 무조건 연속 녹음**: 워치 배터리(3~6시간 내 방전) 및 제3자 대화 불법 녹음 리스크로 인해 기본 제공하지 않습니다.
- **Android 14+ 백그라운드 정책 우회**: OS 제한을 피해 몰래 마이크를 켜는 백그라운드 자동 시작은 구현하지 않습니다.
- **watchOS(Apple Watch) 1차 지원**: Android-First 전략에 따라 Wear OS를 우선 구현합니다.
- **기본 클라우드 STT 강제**: 외부 서버 전송 0% 원칙에 따라 PC 로컬 STT를 기본값으로 합니다.

---

## 2. 전체 시스템 아키텍처 (3-Tier + Dual Sync Transport)

```mermaid
flowchart TD
    W["Wear OS 워치 (:wear, com.byhadong.tday)<br/>60초 롤링 Ogg Opus + AndroidKeyStore 암호화"] -->|"Wearable ChannelClient + SHA-256 ACK<br/>(충전·Wi-Fi 우선 / 수동 전송)"| P["Android 폰 (Edge Collector)<br/>audio_vault + NotificationListener + DwellTracker"]

    P -->|"1순위: 집 Wi-Fi LAN (:42817)<br/>POST /sync + POST /audio/chunks/{chunkId}"| PC["Windows PC 허브 (Local AI Organizer)<br/>whisper-server (:42818) + Ollama (:11434)"]
    P -.->|"2순위 (Opt-in): 외출·AP Isolation 시<br/>E2EE tday-live-sync-v1.json + audio_inbox/*.opus.enc"| GD["Google Drive (drive.file, Tday Backups)<br/>암호화 릴레이 및 PC 처리 후 자동 정리"]
    GD -.->|"PC 폴링 다운로드·복호화 후<br/>처리 완료 오디오 자동 삭제"| PC

    PC -->|"00:00~24:00 타임라인 융합 · DailyDiary<br/>PaymentLog 보강 · HybridSearchEngine 색인"| PC
    PC -->|"최근 30~90일 요약·일기·인덱스 역동기화"| P
```

### 계층별 역할 및 기술 스택

| 계층 | 플랫폼 / 기술 | 핵심 역할 | 저장 및 암호화 | AI 처리 |
| :--- | :--- | :--- | :--- | :--- |
| **1. 워치** | Wear OS (`:wear`, Kotlin + Jetpack Compose for Wear OS) | 원탭/세션/VAD 음성 수집, 긴급 Mute, 최근 5분 즉시 삭제 | `AndroidKeyStore` (`AES/GCM/NoPadding`), 60초 단위 `.opus.enc` | 없음 (경량 VAD만 선택) |
| **2. 폰** | Android (Flutter + Kotlin 네이티브 브릿지) | 워치 청크 수신·재암호화, 4단계 결제알림 수집, 알림 시점 위치 스냅샷, PC/Drive 중계 | `AndroidKeyStore` 기반 `AES-256-GCM` 볼트 + 암호화 수집 큐 | 없음 (0 MB) |
| **3. PC 허브** | Windows Desktop (Flutter + `whisper-server` + `Ollama`) | 로컬 STT 전사·환각 필터, 결제×위치×음성 교차 추론, 00~24시 일기 합성, RAG 검색 | Windows `DPAPI` + `AES-256-GCM` 3계층 로컬 볼트 | 로컬 STT + 로컬 LLM (`LlmRouter`) |
| **4. 클라우드 (Opt-in)** | Google Drive (`drive.file`, `Tday Backups` 폴더) | 외출 시 비동기 E2EE 릴레이(`tday-live-sync-v1.json` + `audio_inbox/`) 및 암호화 백업 | 클라이언트 `AES-256-GCM` 암호화 후 업로드 (처리 완료 오디오 자동 삭제) | 없음 |

### 3계층 로컬 저장소 분리 아키텍처
단일 JSON 볼트(`vault.tdaydb`)에 대용량 전사 텍스트와 임베딩 벡터까지 모두 적재하면 기존 LAN `/sync` 상한(`32 MB`)을 초과하고 UI 직렬화 지연이 발생하므로, 저장소를 3계층으로 분리합니다.

| 계층 | 저장 경로 (PC 기준) | 저장 내용 | 동기화 및 보관 정책 |
| :--- | :--- | :--- | :--- |
| **1계층: 핵심 볼트** | `vault.tdaydb` | 일과·가계부·일정·`DailyDiary`·카테고리·`VoiceCaptureChunk` 메타데이터 | 기존 `POST /sync` / `tday-live-sync-v1.json` 경량 JSON 동기화 (모바일 최근 30~90일 캐시) |
| **2계층: 월별 전사·색인 파티션** | `transcripts/yyyy-MM.tdaytr` | `VoiceTranscriptSegment` + 증분 `RagChunk`(어간·바이그램·벡터 캐시) | PC 전체 영구 보관, 모바일은 최근 30~90일 파티션만 동기화 |
| **3계층: 암호화 오디오 저장소** | `audio_vault/yyyy-MM/<chunkId>.opus.enc` | 60초 단위 개별 IV `AES-256-GCM` 암호화 `.opus` 파일 | `POST /audio/chunks/{chunkId}` 바이너리 스트리밍, 보존 기간 만료 시 파일 단위 즉시 파기 |

---

## 3. 핵심 기능 상세 명세 (`WF-01` ~ `WF-06`)

### `[WF-01]` Wear OS 워치 음성 수집 (`:wear` 네이티브 모듈)
- **패키지 및 서명 필수 규칙**:
  - `Wearable Data Layer`(`ChannelClient`, `MessageClient`, `CapabilityClient`)가 폰과 정상 통신하려면 `:wear` 모듈과 `:app` 모듈이 **반드시 동일한 `applicationId` (`com.byhadong.tday`)와 동일한 서명 키(Debug/Release Keystore)**를 사용해야 합니다.
  - Play Store/사이드로드 배포 충돌을 막기 위해 `versionCode` 체계를 분리(예: 모바일 `1xxxx`, 워치 `2xxxx`)하고, `wear.xml` Capability(`tday_phone_collector`, `tday_watch_recorder`)를 선언합니다.
- **Android 14~16 마이크 FGS(Foreground Service) 준수**:
  - Android 14(API 34) 이상에서는 백그라운드에서 `microphone` 타입 FGS를 임의로 시작할 수 없습니다(`ForegroundServiceStartNotAllowedException`).
  - 따라서 모든 녹음 모드는 **워치 타일(`W-01`), 컴플리케이션(`W-03`), 또는 앱 화면(`W-02`)의 사용자 명시적 탭**으로만 FGS를 시작하며, 녹음 중에는 상시 Ongoing Notification과 화면 인디케이터를 유지합니다.
- **3가지 녹음 모드 (`VoiceCaptureMode`)**:
  1. `VoiceCaptureMode.vad` **(기본 — 원토글 VAD)**: 사용자 명시적 탭 1회(`VAD 수집 켜기`/`끄기`, 타일/컴플리케이션 `toggle_vad`)로 시작·종료하며, `250ms` 에너지 샘플링 + `4000ms` 행오버로 발화가 없는 60초 청크는 무음으로 간주해 제로 와이프 스킵합니다.
  2. `VoiceCaptureMode.oneTap`: 10초~5분 길이의 빠른 보이스 노트 녹음.
  3. `VoiceCaptureMode.session`: 회의·강의·외출 등 시작/종료를 수동 제어하는 연속 세션 녹음.
- **60초 롤링 마이크로 청크 & 개별 암호화**:
  - 오디오 스펙: `Ogg Opus`, 16 kHz, Mono, 16 kbps (분당 약 `120 KB`, 시간당 약 `7.2 MB`).
  - 장시간 녹음 중 파일 손상·메모리 급증을 막기 위해 **60초마다 `chunkSeq`를 회전**하고, deprecated된 Jetpack `EncryptedFile` 대신 `AndroidKeyStore` 마스터 키 기반 `AES/GCM/NoPadding`(12-byte 랜덤 IV + 암호문 + 16-byte 태그)으로 청크 파일을 즉시 봉인합니다.
- **배터리·용량 가드레일**:
  - 워치 배터리 `<= 25%` 도달 시 현재 청크를 안전 마감하고 세션을 자동 종료합니다.
  - 워치 미전송 큐 상한을 `256 MB`(약 35시간 분량)로 제한해 저장공간 고갈을 방지합니다.
- **긴급 프라이버시 UX**:
  - **원탭 Mute**: 즉시 무음 처리 및 현재 청크 분할.
  - **최근 5분 즉시 삭제**: 현재 메모리 버퍼와 직전 5개(`60초 × 5`) 청크 파일을 즉시 파기합니다. 이미 폰으로 전송 완료된 5분 이내 청크가 있다면 `MessageClient` `/voice/revoke_recent` 명령을 전송해 폰·PC까지 연쇄 tombstone 삭제합니다.
  - **금지 구역 자동 일시정지**: 등록된 보안 Wi-Fi SSID 또는 지오펜스 진입 시 녹음을 자동 일시정지합니다.

### `[WF-02]` 워치 → 폰 → PC LAN / Google Drive 이중 동기화 파이프라인
- **1단계: 워치 → 폰 (`Wearable Data Layer`)**:
  - `ChannelClient`(`/voice/chunk`)로 전송 시 워치의 `AndroidKeyStore` `.opus.enc`를 **메모리 내에서만 복호화(`unsealBytes`, 디스크 평문 저장 0건)**하여 `[4B headerLen][UTF-8 headerJson][raw Ogg/Opus]`(`audioByteSize`, `audioSha256`, `sha256` 포함)를 스트리밍합니다.
  - `ConnectivityManager.NetworkCallback` 및 `CapabilityClient` (`tday_phone_collector`) 리스너로 폰/Wi-Fi 연결 복구 시 자동 플러시(`syncPendingChunks`)하며, 단독 Wi-Fi 환경에서는 로컬 암호화 큐(`WATCH_QUEUED`)에 안전하게 보관합니다.
  - 폰이 `PhoneAudioVault` 저장 및 SHA-256 무결성 검증을 마친 뒤 `MessageClient` `/voice/ack` (`leaseDurationMs: 600000`)를 반환하면 워치에 임시 `ackLease`가 부여됩니다.
- **2단계 경로 A (1순위): 폰 → PC LAN (`IoLanSyncService` 확장, 포트 `42817`)**:
  - 기존 `IoLanSyncService._route()`(`lib/core/platform/lan_sync_service_io.dart`)는 `GET /health` 외 `POST` JSON(`maxBodyBytes = 32 MB`)만 처리하므로, 오디오는 메모리 버퍼링을 거치지 않는 **바이너리 스트리밍 라우트**로 분리합니다.
    - `POST /audio/chunks/missing`: 폰이 보유한 `chunkId` 목록(JSON)을 보내면 PC에 없는 `missingChunkIds`만 회신.
    - `POST /audio/chunks/{chunkId}`: `Content-Type: application/octet-stream` 원시 바이트 스트림을 디스크 임시 파일에 직행 저장 → `X-Chunk-Sha256` 검증 → 원자적 rename(청크당 ~120 KB, 타임아웃 60초).
  - 기존과 동일하게 `LanHostGuard`(RFC1918 사설망 IP 제한)와 기기별 `Bearer <authToken>` 인증을 적용합니다.
- **2단계 경로 B (2순위, Opt-in): 폰 ↔ Google Drive ↔ PC 원격 릴레이**:
  - 외출 중이거나 공용 Wi-Fi의 클라이언트 격리(AP Isolation)로 PC LAN 접속이 불가할 때를 대비한 **선택적(opt-in) 경로**입니다.
  - 기존 `GoogleDriveLiveSyncTarget`(`Tday Backups/tday-live-sync-v1.json`)과 `GoogleDriveBackupTarget`(`drive.file`, 5 MB 이하 Multipart / 초과 Resumable 업로드)을 확장합니다.
  - 폰은 클라이언트 측 `AES-256-GCM`(백업 암호 또는 페어링 공유 키 기반 `PBKDF2-HMAC-SHA256` 파생 키)으로 암호화된 청크를 `Tday Backups/audio_inbox/<chunkId>.opus.enc`에 업로드합니다.
  - 켜져 있는 PC 허브가 주기적으로 `audio_inbox/`를 확인해 다운로드·복호화·STT·일기 생성을 수행하고, 결과를 암호화 라이브 동기화 문서에 반영한 뒤 **처리 완료된 Drive `audio_inbox/` 청크는 즉시 자동 삭제**하여 Google Drive 무료 용량(15 GB)을 보호합니다.

### `[WF-03]` GPS + 4단계 결제 알림 파싱 + 음성 3중 교차 추론
- **현행 코드 기반 확장 (`PaymentNotificationParser` & `TdayLocationDwellTracker.kt`)**:
  - 기존 `PaymentNotificationParser`는 4단계 엔진(금융앱·갤럭시워치 삼성페이 `com.samsung.android.samsungpay.gear`·SMS·알림톡 분류 → 광고/혜택 노이즈 제거 → 잔액/누적 제외 및 금액·가맹점·입출금·취소 추출)과 `collected_data_ingest.dart`의 **3분 교차 앱 중복 제거**를 이미 수행합니다.
  - 현행 네이티브 위치·알림 코드의 3가지 보완 사항을 반영합니다:
    1. **오프라인 우선 장소 해석**: 현행 `TdayLocationDwellTracker.kt`의 `android.location.Geocoder` 기본 호출을 제거하고, **1순위 사용자 등록 장소(반경 150m) → 2순위 오프라인 대한민국 행정동 인덱스 → 3순위 좌표 문자열** 순으로 매핑합니다(OS `Geocoder`는 설정에서 명시적 opt-in 시에만 허용).
    2. **비동기 논블로킹 위치 스냅샷 (`NotificationLocationSnapshot`)**: `TdayNotificationListenerService.onNotificationPosted` 메인 바인더 스레드를 블로킹하지 않으면서 결제 알림 수신 즉시 위치를 연결합니다.
       - (a) `TdayLocationDwellTracker`의 현재 체류 앵커 또는 `LocationManager.getLastKnownLocation`이 5분 이내면 즉시 사용(지연 0 ms, 추가 배터리 0%).
       - (b) 5분 초과이고 `ACCESS_BACKGROUND_LOCATION` 권한이 있을 때만 백그라운드 Executor에서 `LocationManager.getCurrentLocation`(API 30+, 5초 타임아웃) 단발 조회 후 스냅샷을 결합합니다.
    3. **네이티브 수집 큐 암호화**: 현행 평문 `SharedPreferences`(`tday_collector_queue`)에 저장되는 알림 원문과 좌표를 `AndroidKeyStore` AES-GCM으로 암호화하여 보관합니다.
- **PC 3중 교차 융합 규칙 (`PaymentLog` × `LocationVisit`/`Snapshot` × `VoiceTranscriptSegment`)**:
  - 결제 시각 `T` 기준 위치 윈도우 `[T - 15분, T + 15분]`와 발화 윈도우 `[T - 30분, T + 20분]`를 결합합니다.
  - `(주)케이엠피지`, `이니시스`, `우아한형제들`처럼 가맹점명이 불명확하거나 `needsUserReview == true`인 결제를 위치 장소명("성수동 카페거리")과 음성 발화("아이스 아메리카노 두 잔이랑 크로플")로 교차 검증하여 `merchant`, `categoryId`, `activityBlockId`(1:N 연결), 더치페이 후보(`isDutchPay`, `myShareAmount`)를 제안합니다.
  - 신뢰도가 낮으면 `PaymentLog.lowConfidenceReview = true`로 가계부 검토 큐에 유지하며, `SourceVersion.userEdited` 레코드는 덮어쓰지 않습니다. 모든 금액은 `int` 원화 정수 및 `PaymentLog.effectiveAmount` 규칙을 따릅니다.

### `[WF-04]` PC 로컬 STT 파이프라인 & 한국어 환각 방어
- **기본 STT 런타임**: Python 설치가 필요 없는 단일 바이너리 기반 **`whisper.cpp` 로컬 HTTP 서버 (`whisper-server`, `127.0.0.1:42818`)**를 기본 채택합니다(Windows CUDA/Vulkan/CPU 자동 폴백; 고급 사용자는 `faster-whisper-server` 등 로컬 OpenAI 호환 엔드포인트 지정 가능).
- **하드웨어 티어별 권장 모델**:
  - **CPU 전용 (RAM 16 GB)**: `ggml-small-q5_1.bin` 또는 `ggml-medium-q5_0.bin` (유휴/야간 배치)
  - **보급형·고급형 GPU (VRAM 8 GB+)**: `ggml-large-v3-turbo-q8_0.bin` (실시간 대비 15~30배속)
- **5단계 정제 및 한국어 환각(Hallucination) 방어**:
  1. 메모리/임시 버퍼에서 `.opus.enc` 복호화 → 16 kHz PCM 디코딩
  2. **Silero VAD 사전 분할**: 무음·잡음 구간을 사전에 잘라내어 Whisper의 무음 환각 유발 차단
  3. **품질 게이트 & 환각 필터링**: `no_speech_prob > 0.6`, `compression_ratio > 2.4`, 반복 토큰 루프 세그먼트 폐기 + 한국어 상투적 환각 패턴("구독과 좋아요", "시청해 주셔서 감사합니다", "자막 제공" 등) 단독 세그먼트 자동 제거
  4. **민감 발화 마스킹 (선택)**: 카드번호·계좌번호·주민등록번호 등 연속 숫자 패턴 자동 마스킹
  5. 월별 파티션(`transcripts/yyyy-MM.tdaytr`) 저장 후 **원본 오디오 보존 정책(`AudioRetentionPolicy`)** 적용 (기본값: `keep7Days` — 전사 완료 7일 후 자동 영구 삭제; 옵션: `deleteAfterStt`, `keep30Days`, `keepForever`)

### `[WF-05]` 00:00 ~ 24:00 멀티모달 자동 일기 & 타임라인 합성 (`DiaryGenerator` 고도화)
- **현행 `DiaryGenerator` (`lib/features/home/data/diary_generator.dart`) 3대 개선**:
  1. **자정 걸침 일과 분할**: 현행 `buildDaySummary()`는 `inDay(a.startUtc)`로만 필터링해 자정을 넘긴 일과(`23:30 ~ 익일 02:00`)가 누락되거나 과대 계산됩니다. `time_split.dart` 분할 규칙을 적용해 당일 `00:00 ~ 24:00` 실제 수행 분(minute)만 반영합니다.
  2. **정확한 지출 집계**: 현행 `p.amount` 단순 합산 대신 **`p.effectiveAmount`**(취소·수입 제외, 부분환불·더치페이 내 부담액 반영)로 지출 합계를 계산하고 수입은 별도 분리합니다.
  3. **시간순 통합 이벤트 그래프 (Chronological Event Graph)**: 활동·지출·메모·장소를 단순 나열하지 않고 `00:00 ~ 24:00` 시간순 에피소드(`[시간대 | 체류 장소 | 활동 | 결제 | 핵심 음성 요약]`)로 병합해 `LlmRouter`에 전달합니다.
- **Map-Reduce 토큰 예산 제어**:
  - 하루 발화량이 많아도(예: 2~3시간 = 2~3만 자) 원문을 그대로 넣지 않고, 1단계로 30~60분 단위 핵심 발화 요약(Map) → 2단계로 00~24시 일기 합성(Reduce)을 수행해 입력 토큰을 `3,000 ~ 4,500 토큰` 이내로 유지합니다.
- **실행 트리거 & 지각 청크(Late-arriving Chunk) 처리**:
  - 익일 `00:05` 이후 첫 동기화 완료 시 전날 일기를 자동 생성하며, 당일 중에도 `오늘 일기 미리 생성`으로 현재까지 초안을 만들 수 있습니다.
  - `DailyDiary.sourceFingerprint`를 통해 어제자 워치 청크가 뒤늦게 도착했음을 감지하면:
    - `isUserEdited == false`: 자동으로 최신 데이터를 반영해 일기를 재합성합니다.
    - `isUserEdited == true`: 사용자 작성 본문은 절대 덮어쓰지 않고 `pendingAiDraftText`에 새 초안을 저장해 `새 음성 기록 반영 제안 보기` 비교/병합 UI를 띄웁니다(`ChangeLog`에 이전 본문 보존).

### `[WF-06]` 로컬 하이브리드 검색 (`HybridSearchEngine` & 증분 인덱스 확장)
- **증분 코퍼스 캐시**: 매 질의마다 `TdayStore.buildLiveSearchCorpus()`가 전 기간 문자열을 재조립하지 않도록, 전사 세그먼트를 **5분/주제 단위 슬라이딩 윈도우(300~400자, 50자 오버랩)**로 묶은 `RagChunk`와 한국어 어간/바이그램 토큰을 월별 파티션(`.tdaytr`)에 증분 캐싱합니다.
- **신규 `RagChunk.sourceType` 및 딥링크 라우팅**:
  - 기존: `'activity'`, `'payment'`, `'note'`, `'subscription'`
  - 추가: `'voice_transcript'`, `'daily_diary'`, `'location_visit'`
  - `ai_search_screen.dart` 출처 카드 탭 시:
    - `'payment'` → `/ledger` (해당 결제 항목 포커스)
    - `'voice_transcript'` / `'activity'` / `'location_visit'` → `/timeline` (해당 날짜·시간대 포커스, 원본 오디오 잔존 시 `startOffsetMs` 구간 재생 바텀시트)
    - `'daily_diary'` → `/home` (해당 날짜 일기 시트 열기)

---

## 4. 데이터 모델 및 프로토콜 명세

### 신규 Enum 및 데이터 모델 (Dart 컨벤션 준수)

```dart
enum VoiceCaptureMode { oneTap, session, vad }
enum VoiceSyncState { watchQueued, onPhone, uploadedDriveInbox, syncedToPc, transcribed, audioPurged, revoked }
enum AudioRetentionPolicy { deleteAfterStt, keep7Days, keep30Days, keepForever }
```

| 모델명 | 주요 필드 | 비고 |
| :--- | :--- | :--- |
| `VoiceCaptureChunk` | `id`, `sessionId`, `chunkSeq`, `sourceDevice`, `captureMode` (`VoiceCaptureMode`), `startedAtUtc`, `durationMs`, `codec` (`'opus'`), `byteSize`, `sha256`, `syncState` (`VoiceSyncState`), `expiresAtUtc`, `isDeleted`, `updatedAtUtc` | 60초 롤링 청크 메타데이터 (`vault.tdaydb` 저장) |
| `VoiceTranscriptSegment` | `id`, `chunkId`, `dateKey`, `startedAtUtc`, `endedAtUtc`, `startOffsetMs`, `endOffsetMs`, `text`, `avgLogProb`, `noSpeechProb`, `locationVisitId`, `activityBlockId`, `linkedPaymentId`, `isRedacted`, `sourceVersion` (`SourceVersion`), `isDeleted`, `updatedAtUtc` | 월별 파티션 `transcripts/yyyy-MM.tdaytr` 저장 |
| `NotificationLocationSnapshot` | `id`, `notificationId`, `capturedAtUtc`, `latitude`, `longitude`, `accuracyMeters`, `placeLabel`, `resolutionSource` (`'savedPlace'\|'offlineAdminDong'\|'dwellAnchor'\|'osGeocoderOptIn'\|'rawCoords'`) | 결제·예약 알림 수신 시점 1회 위치 스냅샷 |
| `DailyDiary` (확장) | 기존(`dateKey`, `text`, `engine`, `model`, `createdAtUtc`, `isUserEdited`) + `sourceFingerprint`, `pendingAiDraftText`, `totalExpenseKrw` (`int`), `totalIncomeKrw` (`int`), `visitedPlaces`, `voiceChunkCount`, `evidenceRefs`, `updatedAtUtc` | 기존 JSON 하위 호환 100% 유지 |

### 프로토콜 엔드포인트 명세

| 구간 | 채널 / 엔드포인트 | 페이로드 / 헤더 | 무결성 및 보안 |
| :--- | :--- | :--- | :--- |
| **워치 → 폰** | `ChannelClient` (`/voice/chunk`) | 메타 헤더 + `.opus.enc` 스트림 | SHA-256 검증 후 `MessageClient` `/voice/ack` |
| **워치 ↔ 폰** | `MessageClient` (`/voice/revoke_recent`) | `{ cutoffUtc, sessionId }` | 직전 5분 이내 청크 연쇄 tombstone 삭제 |
| **폰 → PC LAN** | `POST /audio/chunks/missing` | `{ chunkIds: [...] }` | `LanHostGuard` + `Bearer <token>` |
| **폰 → PC LAN** | `POST /audio/chunks/{chunkId}` | `application/octet-stream` + `X-Chunk-Sha256` | 디스크 스트리밍 저장 후 해시 검증·원자적 rename |
| **폰 ↔ Drive** | `Tday Backups/audio_inbox/<chunkId>.opus.enc` | 클라이언트 `AES-256-GCM` 암호화 바이트 | `drive.file` 범위, PC 처리 후 즉시 자동 삭제 |

---

## 5. 화면 및 UX 확장 명세 (`TdayRoute` & `SCREEN_SPEC` 매핑)

### Wear OS 신규 화면 (`:wear`)
- **`W-01` 빠른 녹음 타일 (Tile)**: 원탭 보이스 노트 시작/중지, 오늘 녹음 건수·상태 표시.
- **`W-02` 녹음 컨트롤 화면**: 경과 시간, 음량 인디케이터, `일시정지(Mute)`, `최근 5분 삭제`, `저장 후 종료` 버튼.
- **`W-03` 워치페이스 컴플리케이션**: 현재 녹음 상태(대기/녹음 중/음소거) 표시 및 탭 시 즉시 녹음 진입.
- **`W-04` 워치 동기화 상태 화면**: 미전송 청크 수, 용량 사용률(`256 MB` 상한), `지금 폰으로 전송` 버튼.

### 기존 Tday 화면 연계 변경점

| 라우트 (`TdayRoute`) | 화면명 (`SCREEN_SPEC` / `README`) | 추가·변경 사항 |
| :--- | :--- | :--- |
| `/home` (`SCR-003` / `SCR-001`) | 홈 대시보드 | 오늘의 음성 녹음 시간·건수, `DailyDiary` 자동 생성·병합 제안 배지 |
| `/timeline` (`SCR-004` / `SCR-003`) | 작성·타임라인 | 시간 블록 내 연결된 음성 전사 스니펫, 위치 배지, 잔존 오디오 구간 재생 시트 |
| `/ledger` (`SCR-005` / `SCR-004`) | 가계부 | 결제 상세에 GPS 추론 장소·음성 근거 표시, `lowConfidenceReview` 검토 큐 연계 |
| `/search` (`SCR-008` / `SCR-006`) | AI 검색 | `음성`·`일기`·`장소` 필터 칩 추가, 출처 카드에서 타임라인/오디오 구간 점프 |
| `/pairing` (`SCR-002` / `SCR-009`) | PC LAN 연동 | 워치→폰→PC 3단계 오디오 동기화 대기열 및 청크 전송 상태 표시 |
| `/llm` (`SCR-012` / `SCR-010`) | PC 로컬 LLM & BYOK | `whisper-server` 로컬 STT 모델 선택·상태 점검 및 환각 필터 설정 |
| `/integrations` · `/cloud-backup` | 연동 & 클라우드 백업 | Google Drive `audio_inbox/` E2EE 오디오 릴레이 opt-in 토글 및 자동 정리 상태 |
| `/settings` (`SCR-010` / `SCR-007`) | 설정 & 데이터 주권 | 원본 오디오 보존 주기(`AudioRetentionPolicy`), 금지 구역(Wi-Fi/지오펜스), 사용자 장소 관리 |

---

## 6. 보안, 프라이버시 및 법·규제 대응 설계

1. **통신비밀보호법 준수**:
   - 본인 참여 대화만 기록하는 것을 원칙으로 하며, Android 14+ 마이크 사용 상시 알림 및 워치/폰 인디케이터를 강제 노출합니다.
   - 제3자 간 대화나 민감 상황 녹음을 막기 위해 **원탭 Mute**, **최근 5분 연쇄 삭제(`/voice/revoke_recent`)**, **금지 구역 자동 일시정지**를 제공합니다.
2. **위치정보법 대응**:
   - 현행 `TdayLocationDwellTracker.kt`의 OS `Geocoder` 기본 호출을 비활성화하고, **사용자 등록 장소 + 오프라인 행정동 인덱스**를 기본으로 사용하여 외부 좌표 전송을 0건으로 유지합니다.
3. **전 계층 암호화 및 데이터 주권**:
   - 워치·폰(`AndroidKeyStore` AES-256-GCM), 네이티브 수집 큐(암호화 저장), PC(`DPAPI` + 3계층 암호화 볼트), Google Drive(클라이언트 E2EE) 전 구간 암호화를 적용합니다.
   - 기존 **2단계 영구 삭제** 실행 시 워치·폰·PC·Drive `audio_inbox/`의 오디오와 전사 데이터를 일괄 파기합니다.
   - 시스템 로그에는 개인정보, 금액, 좌표, 전사 텍스트 원문을 절대 기록하지 않습니다.

---

## 7. 비기능 요구사항 및 리소스·토큰 예산

| 항목 | 목표치 | 산출 근거 및 비고 |
| :--- | :--- | :--- |
| **오디오 저장 용량** | 시간당 `7.2 MB`, 7일 보관 시 약 `100.8 MB` | `16 kbps Ogg Opus` (`2 KB/s` = `120 KB/분`), 하루 실제 발화 2시간(`14.4 MB`) 기준 |
| **워치 배터리** | 원탭 일 10회 `< 3%`, 연속 세션 시간당 `8~12%` | 배터리 `<= 25%` 도달 시 자동 저장 및 종료 |
| **폰 배터리** | 알림 위치 스냅샷 + 중계 일 추가 소모 `<= 2%` | 5분 이내 캐시/체류 앵커 재사용(추가 GPS 0%) |
| **PC LAN 전송** | 하루 2시간 분량(`14.4 MB`) `1초 미만` | 집 Wi-Fi 실효 `20 MB/s` 기준 (`POST /audio/chunks/{chunkId}` 스트리밍) |
| **PC STT + 일기 합성** | 하루치 총 `2~3분 이내` (보급형 GPU 기준) | `large-v3-turbo` 전사 + Map-Reduce 요약(일기 프롬프트 `<= 4,500 토큰`) |
| **로컬 검색 지연** | `60 ms 이내` | 월별 파티션(`.tdaytr`) 내 증분 `RagChunk` + 어간/바이그램 캐시 기준 |

---

## 8. 단계별 구현 로드맵 및 검증 기준

### Phase 1 — 폰 + PC 멀티모달 파이프라인 & 오프라인 위치 정합성 MVP
- **구현 범위**:
  - `TdayLocationDwellTracker.kt` 오프라인 장소 해석 우선 전환 및 네이티브 수집 큐 암호화
  - 결제 알림 비동기 위치 스냅샷(`NotificationLocationSnapshot`) + 폰 빠른 음성 메모 녹음
  - `IoLanSyncService` 바이너리 스트리밍(`/audio/chunks/missing`, `/audio/chunks/{chunkId}`)
  - PC `whisper-server` 연동 + Silero VAD·환각 필터링 + 3계층 저장소 분리
  - `DiaryGenerator` 개선(자정 분할·`effectiveAmount`·시간순 Map-Reduce·`sourceFingerprint`) 및 증분 `HybridSearchEngine` 색인
- **완료 기준**: 워치 없이 폰 녹음 + 결제 알림 + GPS가 PC로 동기화되어 정확한 00~24시 일기와 가계부 추론이 생성되고, 로컬 검색에서 근거 카드가 60 ms 이내에 조회됨.

### Phase 2 — Wear OS 컴패니언 앱 (`:wear`) 및 근거리 파이프라인
- **구현 범위**: `:wear` 모듈 신설(동일 `applicationId` 및 서명), 사용자 명시 트리거 FGS + 60초 롤링 `AndroidKeyStore` 암호화 녹음, `W-01`~`W-04` UI, `ChannelClient` 배치 전송 + `/voice/ack`, `/voice/revoke_recent` 최근 5분 연쇄 삭제.
- **완료 기준**: 워치에서 녹음한 음성이 폰을 거쳐 PC까지 자동 전달되고, ACK 후 워치 원본 삭제 및 최근 5분 연쇄 삭제가 정상 동작함.

### Phase 3 — Google Drive E2EE 오디오 릴레이 & 프라이버시 자동화 고도화
- **구현 범위**: 외출 시 Google Drive `audio_inbox/` E2EE 릴레이 및 PC 처리 후 자동 정리, VAD 구간 녹음 모드, 금지 구역 자동 일시정지, 민감 숫자 마스킹, 원본 오디오 보존 주기(`AudioRetentionPolicy`) 자동 파기 스케줄러.
- **완료 기준**: 공용 Wi-Fi 환경에서도 Drive 릴레이를 통해 PC에서 일기가 생성되며, 처리 완료된 Drive 오디오와 보관 기간이 지난 로컬 `.opus.enc` 파일이 자동 삭제됨.

---

## 9. 구현 착수 전 확정할 의사결정 사항 (Open Decisions)

| 번호 | 결정 항목 | 선택지 | 권장 기본값 (Recommended) |
| :--- | :--- | :--- | :--- |
| **1** | 대상 Wear OS 기기 및 `minSdk` | Wear OS 3.5+ (`API 30`) vs Wear OS 4+ (`API 33`) | **Wear OS 4+ (`API 33`, Galaxy Watch 4 이상)** — 최신 FGS·배터리 최적화 안정성 |
| **2** | PC 로컬 STT 런타임 배포 방식 | 앱 내장 번들 vs 설정 화면 온디맨드 다운로드 | **온디맨드 다운로드 (`whisper-server`)** — Ollama와 동일하게 설치 파일 경량화 유지 |
| **3** | 원본 오디오 기본 보관 기간 | `deleteAfterStt` vs `keep7Days` vs `keep30Days` | **`keep7Days` (전사 후 7일 보관 후 자동 삭제)** — 오인식 확인 여유 + 용량 절약 균형 |
| **4** | Google Drive 오디오 릴레이 기본값 | 기본 활성 vs 별도 Opt-in | **텍스트/일기만 기본 동기화, 오디오 릴레이는 별도 Opt-in** (처리 후 즉시 삭제) |
| **5** | 오프라인 행정동 데이터 범위 | 대한민국 읍·면·동 경량 인덱스 vs 사용자 장소만 | **대한민국 읍·면·동 중심점 경량 에셋(`~1.5 MB`) + 사용자 장소 우선** |

## 10. v2.0 → v2.1 확정 보완 패치 (2026-12-24)

v2.0 교차 점검에서 식별된 배포·키 관리·삭제 레이스 컨디션 리스크를 아래 3대 확정 기준으로 잠급니다.

### 10.1 배포 및 버전 코드 전략 (Override Rule 1 — Wear OS 컴패니언)
- `:app`(모바일)과 `:wear`(워치)는 `Wearable Data Layer` 통신을 위해 **동일 `applicationId = "com.byhadong.tday"`와 동일 릴리스 서명 키(`android/key.properties`)**를 유지합니다.
- Play Console 및 사이드로드 배포 충돌을 방지하기 위해 `versionCode` 대역을 엄격히 분리합니다.
  - 모바일/데스크톱(`0.2.4` 등): `1xxxx` 대역
  - 워치(`0.1.0`): `2xxxx` 대역 (`versionCode = 20002`, `versionName = "0.1.0"`)
- Google Play Console 등록 시 **멀티 폼팩터(Wear OS) 트랙 호환성 사전 점검**을 수행하고, 독립형 앱이 아닌 컴패니언 앱 기준으로 릴리스 트랙·메타데이터·스크린샷을 구성합니다.

### 10.2 E2EE 암호화 키 관리·회전·복구 규칙 (Override Rule 2)
- Drive `audio_inbox/*.opus.enc` 및 동기화용 공유/파생 키는 평문 파일·소스 코드·환경변수 하드코딩을 전면 금지합니다.
- **키 저장소 및 암호화 포맷**:
  - Android 워치/폰: `AndroidKeyStore` (`AES/GCM/NoPadding`, 256-bit, 버전별 키 별칭 예: `tday_watch_audio_master_v1`). 모든 청크 파일은 **버전 헤더(`keyVersion` / `keyId`) + 12-byte 랜덤 IV + 암호문 + 16-byte GCM 태그** 엔벨로프 형식으로 봉인합니다.
  - Windows PC 허브: Windows `DPAPI` / `SecretStore` 기반 로컬 시크릿 스토어.
- **키 파생 및 회전(Rotation)**:
  - 기기 페어링 시 생성한 공유 시크릿(또는 사용자 백업 암호)에서 `PBKDF2-HMAC-SHA256`으로 Drive `audio_inbox/*.opus.enc` 및 릴레이 키를 파생합니다.
  - 키 회전 시 새 버전 별칭(`tday_watch_audio_master_v2` 등)을 발급하고 청크 엔벨로프 헤더에 `keyVersion`을 기록하여 기존 미전사 청크의 복호화를 보장합니다. 구 키는 미전사 청크가 `0`건이 된 뒤 안전하게 폐기합니다.
- **복구(Recovery)**: 기기 분실/재설치 시 백업 암호 또는 PC 허브 로컬 복구 키로 재파생하며, 키가 없을 경우 기존 암호화 청크는 복호화 불가 상태로 안전하게 격리합니다.

### 10.3 삭제 우선순위 및 멱등성 상태 머신 (Override Rule 3)
네트워크 지연·중복 재전송·`/voice/revoke_recent`가 겹쳐도 **전사 완료 전 원본 유실**이 발생하지 않도록 삭제 우선순위(Priority 1 > 2 > 3)와 상태 머신(`ackLease`, `transcribedAt`, `epoch`)을 아래와 같이 고정합니다.

1. **Priority 1 (최우선 가드): 전사(`transcribedAt != null`, `VoiceSyncState.transcribed`) 및 SHA-256 무결성 검증(`integrityVerified == true`) 완료 전 원본 오디오 삭제 엄격 금지**
   - 두 조건이 모두 충족되기 전까지 워치·폰·PC·Drive 어디에서도 원본 `.opus.enc` 청크를 자동 삭제할 수 없습니다.
   - 워치→폰 전송(`/voice/ack`) 시에는 영구 삭제가 아닌 **`ackLease`(임시 임대 상태)**만 부여하여 내구성 검증 전 조기 파기를 방지하며, 로컬 파기 역시 Priority 1 게이트를 통과해야만 실행됩니다.
2. **Priority 2: 보존 만료 및 릴레이 정리**
   - `transcribedAt`이 기록되고 `integrityVerified == true`인 청크에 한해 기본 보존 정책(`keep7Days`, `transcribedAt` 기준 기산) 만료 후 로컬 오디오를 자동 파기합니다.
   - Google Drive `audio_inbox/` 청크는 PC 다운로드·복호화·전사·무결성 검증 완료 후 즉시 자동 삭제하여 무료 용량(15 GB)을 보호합니다.
3. **Priority 3: 최근 5분 연쇄 삭제 (`/voice/revoke_recent`) & `chunkId:epoch` 멱등성**
   - 모든 삭제·전송 요청에는 `chunkId:epoch` 멱등성 키를 부여하여 중복/지연 요청의 재실행을 방지합니다.
   - Priority 1과 충돌하는 미전사 청크에 대해 일반 삭제가 요청되면 **`GUARD_BLOCKED_UNTRANSCRIBED`** 상태로 차단됩니다.
   - 반면 사용자가 명시적 즉시 파기(**`forceRevoke = true`**)를 선택한 경우에만 예외적으로 **제로 와이프(zero-wipe) + tombstone 기록 + `forceRevoke` 감사(audit) 상태**를 남기고 즉시 파기합니다.

### 10.4 Open Decisions 확정 반영 (v2.0 §9 업데이트)
- **§9-1 대상 Wear OS 기기**: Wear OS 4+ (`API 33`)
- **§9-2 STT 런타임**: `whisper-server` 온디맨드 다운로드 (`127.0.0.1:42818`)
- **§9-3 오디오 기본 보관**: `keep7Days` (**단, `transcribedAt` 완료 후 7일 기산**)
- **§9-4 Drive 오디오 릴레이**: 텍스트/일기 기본 동기화, 오디오 릴레이 별도 Opt-in
- **§9-5 오프라인 행정동**: 대한민국 읍·면·동 경량 인덱스(`~1.5 MB`) + 사용자 장소 우선