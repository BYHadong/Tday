# Tday — 로컬 퍼스트 올인원 일과·가계부·루틴·AI 회고 워크스페이스

> **"Capture Light on Mobile, Synthesize Deep on PC"**  
> 외부 클라우드 전송 **0%** · 구독료 **$0** · 100% 내 기기 안에 머무는 일과·지출·루틴 통합 관리 앱

Tday는 **모바일에서 3초 만에 가볍게 기록**하고, **PC에서 로컬 AI와 3축 통계로 깊게 회고**할 수 있도록 설계된 크로스 플랫폼(Android · Windows 데스크톱) 개인 생산성 워크스페이스입니다.  
모든 데이터는 기기 내 암호화 저장소에 보관되며, 사용자 수정본 보호(`SourceVersion`)와 변경 이력(`ChangeLog`) 기반 되돌리기(Undo)를 통해 자동화 기능 사용 중에도 데이터 주권을 지킵니다.

---

## 1. 앱 기능 설명

### 핵심 설계 원칙
- **완전한 로컬 퍼스트(Local-First)**: 외부 서버나 클라우드 DB 없이 Android KeyStore / Windows DPAPI 기반 AES-256-GCM 암호화 저장소에만 데이터를 저장합니다.
- **사용자 수정본 보호 (`SourceVersion`)**: AI 자동 추출이나 LAN 동기화 병합 시에도 사용자가 직접 수정한 기록(`manual`)은 덮어쓰지 않고 우선 보존합니다.
- **변경 이력 및 되돌리기 (`ChangeLog`)**: 모든 주요 변경 사항을 기록하여 실수로 수정·삭제한 항목을 즉시 되돌릴 수 있습니다.

### 주요 기능 (`F-01` ~ `F-05`)

| 코드 | 영역 | 상세 기능 |
| :--- | :--- | :--- |
| **F-01** | **일과 & 타임라인** | • **분 단위 24시간 타임라인**: 하루 일과를 시작~종료 시간 블록으로 시각화<br>• **자정 연결 분할**: `23:30 ~ 익일 06:30` 같은 자정 넘김 일과를 자동으로 전날/다음날로 연결·표시<br>• **3초 빠른 기록**: 어디서든 즉시 일과/지출/메모 입력<br>• **루틴 템플릿 & 1:N 결제 연결**: 자주 쓰는 일과 템플릿 원클릭 적용 및 하나의 일과에 여러 결제 내역(1:N) 연결 |
| **F-02** | **가계부 & 예산** | • **KRW 정수 가계부**: 소수점 오차 없는 원화 정수 연산<br>• **더치페이·부분환불·취소 처리**: 실제 부담액 기준 정확한 지출 집계<br>• **저신뢰 AI 검토 큐**: 알림/AI 파싱 결과 중 신뢰도가 낮은 항목을 별도 검토 큐에서 승인·수정<br>• **중복 결제 병합**: 동일 시간·금액·가맹점 중복 감지 및 병합<br>• **구독 & 예산 관리**: 월간 예산 게이지 및 다가오는 구독 결제일(D-Day) 추적 |
| **F-03** | **캘린더 & 할일·루틴** | • **리디자인된 월간 / 주간 캘린더**: 확대된 고정폭 날짜 숫자와 캘린더 셀 내 할일·예정·루틴 직접 표시<br>• **할일(Todo) · 예정 · 루틴 스트릭**: 반복 루틴 연속 달성일(Streak) 추적<br>• **AI 예약 초안 승인 & 일과 전환**: 메시지/알림에서 추출된 약속 초안을 승인하거나 완료된 할일을 타임라인 일과로 즉시 전환 |
| **F-04** | **3축 통계 & 로컬 AI 검색** | • **시간 × 지출 × 루틴 3축 누수 탐지**: 시간 낭비와 충동 지출의 상관관계 분석<br>• **요일 × 시간 히트맵**: 주간 활동·소비 패턴 시각화<br>• **하이브리드 RAG 검색 (`BM25 + Vector RRF`)**: 자연어 질문으로 과거 일과·지출·메모 통합 회고 검색<br>• **4종 CSV·XLSX 가져오기**: 기존 `지출`·`일과`·`일일계획`·`구독` 엑셀/CSV 파일 일괄 임포트<br>• **리포트 내보내기**: Markdown, CSV, HTML 형식의 주간/월간 리포트 생성 |
| **F-05** | **보안·백업·로컬 AI 설정** | • **테마**: 라이트 / 다크 / 시스템 자동 전환<br>• **PIN 잠금**: 4자리 PIN 기반 앱 잠금 오버레이 (백그라운드 복귀 시 스택 보존)<br>• **클린 로컬 볼트 & 암호화 백업**: 테스트/데모 시드 데이터 없는 클린 시작(`schemaVersion 3` 자동 정리 마이그레이션), AES-256-GCM 암호화 백업 파일 생성·복원 및 opt-in Google Drive / OneDrive 자동 백업·보관 정책(`무제한` 기본값 `0`, 7/14/30일 선택)<br>• **2단계 영구 삭제**: 실수 방지를 위한 2단계 확인 후 로컬 데이터 및 시크릿(`SecretStore`) 완전 초기화<br>• **16종 커스텀 벡터 카테고리 아이콘**: 시간 · 지출 · 공통 계층형 카테고리 커스터마이징 및 전 화면 적용<br>• **로컬 Ollama & 선택적 BYOK / 자동 일기**: PC 내 Ollama(`127.0.0.1:11434`) 연동 및 명시적 동의 기반 OpenAI / Gemini / Claude BYOK(모바일/워치 `canUseLlm` 게이팅 + provider-native JSON 모드), 하루 자동 일기 생성<br>• **3단계 수면 감지**: Health Connect → Sleep API → 휴리스틱 폴백 순으로 수면 시간 자동 감지·보호<br>• **결제 알림 정밀 파싱 & 구독 자동 매칭**: `가맹점명`/`이용가맹점` 우선 추출 및 활성 구독 금액·결제일(±3일/월말 보정)·이름 기반 자동 매칭<br>• **Wear OS 워치 컴패니언 (`Tday-wear-v0.1.1.apk`)**: 원형 전송 진행 UI(`보낸 파일 N / 전체 M`, `남은 K개`), SHA-256 검증 ACK 즉시 로컬 파일 제로 와이프·삭제, 폰↔워치 3상태 VAD 바통 패스(`대기 중` / `백업 녹음 중` / `꺼짐`)<br>• **Google Workspace 연동 개선**: 로컬 로그인 상태 기준 정직한 연결 표시(`미연결` / `계정 연결`), 범위 계층 인식, 선택 서비스별 독립 동기화, Google 캘린더 · Google Tasks 양방향 동기화 및 Gmail 읽기 전용 일정 추천 ([연동 설정 가이드](docs/INTEGRATIONS_SETUP.md)) |

---

## 2. 기술 스택

### 클라이언트 & UI
- **프레임워크**: Flutter `3.50.x`, Dart `^3.14.3`
- **디자인 시스템**: Material 3 (`package:material_ui`), Sky + Pastel 디자인 토큰 시스템, 섹션 카드형 작성 디자인 시스템(PC·모바일 공통 Primary 헤더/배경 + 고대비 화이트/블랙 섹션 카드 및 아이콘 중심 직관적 입력 UI), 16종 커스텀 벡터 카테고리 아이콘, 숫자 정렬을 위한 고정폭(`tabularFigures`) 타이포그래피
- **상태 관리**: `flutter_riverpod` 3
- **내비게이션**: `go_router` 18
  - **적응형 3단 셸(Adaptive Shell)**:
    - Mobile (`< 600px`): 5탭 하단 `NavigationBar`
    - Tablet (`600 ~ 1023px`): 좌측 `NavigationRail`
    - Desktop (`>= 1024px`): 좌측 240px 고정 `NavigationDrawer`
  - **스택 보존형 PIN 잠금 오버레이**: 잠금 해제 시 기존 탐색 스택과 스크롤 위치 유지

### 로컬 암호화 저장소 & 네이티브 브릿지
- **Android (Kotlin)**:
  - `NotificationListenerService`: 금융·결제·일정 알림 실시간 수신 및 오프라인 큐 적재
  - `SQLiteOpenHelper` + `AndroidKeyStore` (`AES-256-GCM`): 기기 하드웨어 키스토어 기반 로컬 DB 암호화
- **Windows (C++ / Win32)**:
  - `GetOpenFileNameW` / `GetSaveFileNameW`: 네이티브 파일 선택 및 저장 다이얼로그
  - `DPAPI` (`crypt32.lib`): Windows 사용자 계정 기반 암호화 키 보호
  - `AES-256-GCM` / `PBKDF2-HMAC-SHA256`: 로컬 암호화 볼트 및 백업 파일 암·복호화

### 로컬 AI & LAN 통신
- **로컬 LLM (Ollama)**: `127.0.0.1:11434` REST API를 통한 JSON 구조화 추출 및 일일 브리핑 생성
- **오프라인 폴백 파서**: LLM 미연결 환경에서도 동작하는 순수 Dart 한국어 결제/일정 알림 정규식·휴리스틱 파서
- **하이브리드 검색 엔진**: 순수 Dart `HybridSearchEngine` (BM25 키워드 점수 + Cosine Vector 유사도 + RRF 순위 융합)
- **LAN 동기화**: RFC1918 사설망 전용 `LanHostGuard` 및 로컬 HTTP `/sync` (`포트 42817`) 기반 충돌 보호(`SourceVersion`) 병합
- **스프레드시트 파서**: 외부 의존성 없는 순수 Dart `.xlsx` / `.csv` 파서

### 프로젝트 폴더 구조
```text
Tday/
├── android/                 # Android 네이티브 (Kotlin NotificationListener, KeyStore SQLite)
├── windows/                 # Windows 네이티브 (C++/Win32 파일 다이얼로그, DPAPI, AES-256-GCM)
├── lib/
│   ├── app/                 # 앱 진입점, GoRouter 라우팅, 적응형 3단 셸, 테마 토큰
│   ├── core/                # 공통 모델, SourceVersion/ChangeLog, 암호화, LAN 동기화, AI/RAG 엔진
│   └── features/            # 기능별 모듈 (home, timeline, ledger, calendar, stats, search, settings)
├── test/                    # 단위·위젯·통합 테스트
└── docs/                    # 문서 및 README 스크린샷 (docs/screenshots/readme/)
```

### 전체 화면 구성 (`SCR-001` ~ `SCR-012`)

| 화면 ID | 화면명 | 주요 역할 |
| :--- | :--- | :--- |
| **SCR-001** | 홈 대시보드 | 월간 예산·오늘 활동시간 링, AI 오늘 브리핑, 오늘의 타임라인, 다가오는 Todo·구독 |
| **SCR-002** | 캘린더 | 월간/주간 뷰, 확대된 고정폭 날짜 숫자·셀 내 할일·예정·루틴 직접 표시, AI 예약 초안 관리 |
| **SCR-003** | 작성 · 타임라인 | 분 단위 24시간 타임라인 편집, 3초 빠른 기록, 루틴 템플릿, 자정 연결 일과 |
| **SCR-004** | 가계부 | 지출/수입 내역, 더치페이·환불 처리, 저신뢰 AI 검토 큐, 중복 병합, 구독·예산 |
| **SCR-005** | 통계 | 시간×지출×루틴 3축 누수 탐지, 요일×시간 히트맵, 카테고리별 분석 |
| **SCR-006** | AI 검색 | 하이브리드 BM25+Vector RRF 기반 자연어 회고 검색 및 근거 카드 |
| **SCR-007** | 설정 & 데이터 주권 | 테마, 언어, PIN 잠금, 백업/복원, 2단계 영구 삭제, 하위 설정 진입 |
| **SCR-008** | 카테고리 관리 | 시간 / 지출 / 공통 계층형 카테고리 추가·수정·정렬 |
| **SCR-009** | PC LAN 연동 | QR 코드 / IP 입력을 통한 모바일–PC 사설망(`42817`) 동기화 |
| **SCR-010** | PC 로컬 LLM & BYOK | Ollama(`127.0.0.1:11434`) 모델 선택 및 선택적 BYOK API 키 설정 |
| **SCR-011** | 리포트 Export / Import | 4종 CSV·XLSX 가져오기 및 Markdown/CSV/HTML 리포트 내보내기 |
| **SCR-012** | 온보딩 & PIN 잠금 | 첫 실행 온보딩 가이드 및 4자리 PIN 잠금 오버레이 |

---

## 3. 사용 방법

### 일반 사용자 설치 및 실행 (`GitHub Releases v0.2.5`)

#### Android (`Tday-android-v0.2.5.apk`)
1. GitHub Releases에서 `Tday-android-v0.2.5.apk`를 다운로드하여 설치합니다.
2. 첫 실행 시 간단한 온보딩 가이드를 진행합니다.
3. **(선택) 결제/일정 알림 자동 수집 설정**:  
   Android 13 이상에서 APK 사이드로드 설치 시 보안 정책상 알림 접근이 제한될 수 있습니다.  
   - `설정 → 애플리케이션 → Tday → 우측 상단 ⋮ → 제한된 설정 허용`을 먼저 활성화한 뒤,  
   - 앱 내 안내 또는 기기 `알림 접근 허용` 설정에서 Tday를 켜주세요.
4. **(선택) 보안 잠금**: `설정 → 앱 잠금`에서 4자리 PIN을 설정할 수 있습니다.

#### Wear OS 컴패니언 (`Tday-wear-v0.1.1.apk`)
1. GitHub Releases에서 `Tday-wear-v0.1.1.apk`를 다운로드합니다. (Android 앱과 동일한 릴리스 키 `CN=BYC, C=KR`로 서명되어 Wearable Data Layer가 안전하게 동작합니다.)
2. 워치에서 **개발자 옵션 → 무선 디버깅**을 활성화한 뒤 PC에서 설치합니다:
   ```powershell
   adb pair <워치_IP>:<페어링_포트>
   adb connect <워치_IP>:<연결_포트>
   adb -s <워치_IP>:<연결_포트> install Tday-wear-v0.1.1.apk
   ```
3. 전송 완료 시 원형 진행 UI(`보낸 파일 N / 전체 M`, `남은 K개`)가 표시되며, 폰의 SHA-256 무결성 검증 ACK 수신 즉시 워치 내 `.opus.enc` 파일이 안전하게 삭제됩니다.
4. 폰의 `설정 → PC/워치 연동`에서 **백업 녹음**을 켜두면 워치 VAD 상태에 따라 3상태 바통 패스(`대기 중 · 워치 VAD 중단 시 자동 인계` / `백업 녹음 중` / `꺼짐`)가 자동 동작합니다.

#### Windows 데스크톱 (`Tday-windows-v0.2.5.zip`)
1. GitHub Releases에서 `Tday-windows-v0.2.5.zip`을 다운로드하고 **전체 압축을 해제**합니다.
2. 압축 해제된 폴더 내 `tday.exe`를 실행합니다.
   - ⚠️ **주의**: `tday.exe`는 같은 폴더의 `flutter_windows.dll` 및 `data\` 폴더와 반드시 함께 있어야 실행됩니다.
   - Windows SmartScreen 경고가 표시되면 `추가 정보 → 실행`을 눌러 실행하세요.

---

### 주요 사용 가이드

1. **빠른 기록 & 타임라인 작성**  
   상단 빠른 기록 버튼(`+`)으로 일과·지출·할일을 3초 만에 기록하거나, `작성·타임라인` 탭에서 시간 블록을 드래그/편집합니다. 자정을 넘기는 수면·야간 작업은 자동으로 `자정 연결` 배지로 이어집니다.
2. **가계부·구독·예산 및 기존 엑셀/CSV 가져오기**  
   `가계부` 탭에서 지출을 기록하고 더치페이/부분환불을 정산할 수 있습니다. 기존에 쓰던 `지출`·`일과`·`일일계획`·`구독` 4종 `.csv` / `.xlsx` 파일은 `설정 → 리포트 Export / Import`에서 한 번에 가져올 수 있습니다.
3. **캘린더 할일·루틴·예약 관리**  
   `캘린더` 탭에서 월간/주간 일정을 확인하고, 루틴 체크로 연속 달성일(Streak)을 쌓거나 완료한 할일을 타임라인 일과로 전환하세요.
4. **3축 통계·로컬 AI 회고 검색·리포트 내보내기**  
   `통계` 탭에서 시간×지출×루틴 누수를 점검하고, `AI 검색` 탭에서 *"지난주 점심 지출 얼마였지?"*처럼 자연어로 과거 기록을 찾아보세요. 주간/월간 리포트는 Markdown, CSV, HTML로 내보낼 수 있습니다.
5. **PC 로컬 LLM(Ollama) 및 모바일–PC LAN 동기화**  
   - PC에 [Ollama](https://ollama.com/)가 실행 중이면 `설정 → PC 로컬 LLM & BYOK`에서 로컬 모델(`127.0.0.1:11434`)을 연결해 AI 브리핑과 구조화 추출을 사용할 수 있습니다.
   - 같은 Wi-Fi(사설망)에 연결된 모바일과 PC는 `설정 → PC LAN 연동`에서 포트 `42817`을 통해 데이터를 안전하게 동기화할 수 있습니다.
6. **암호화 백업 및 복원**  
   `설정 → 프라이버시 & 데이터 주권`에서 AES-256-GCM 암호화 백업 파일을 내보내고, 기기 변경 시 3단계 검증을 거쳐 안전하게 복원하세요.

---

### 소스 코드 빌드 및 테스트 (개발자용)

```powershell
# 의존성 설치
flutter pub get

# 정적 분석
flutter analyze

# 단위 및 위젯 테스트
flutter test

# 릴리즈 빌드 (Android APK / Windows 데스크톱)
flutter build apk --release
flutter build windows --release
```

---

## 4. 앱 화면

### 데스크톱 (`1440×900`)

| 홈 대시보드 | 타임라인 | 가계부 |
| :---: | :---: | :---: |
| ![데스크톱 홈](docs/screenshots/readme/desktop_home.png) | ![데스크톱 타임라인](docs/screenshots/readme/desktop_timeline.png) | ![데스크톱 가계부](docs/screenshots/readme/desktop_ledger.png) |
| 월간 예산·활동시간·오늘의 타임라인·AI 브리핑 | 분 단위 24시간 타임라인 및 자정 연결 일과 | 지출 내역·예산·구독·더치페이/검토 큐 |

| 캘린더 | 3축 통계 | AI 회고 검색 |
| :---: | :---: | :---: |
| ![데스크톱 캘린더](docs/screenshots/readme/desktop_calendar.png) | ![데스크톱 통계](docs/screenshots/readme/desktop_stats.png) | ![데스크톱 AI 검색](docs/screenshots/readme/desktop_search.png) |
| 월간/주간 일정·할일·루틴 스트릭 관리 | 시간×지출×루틴 누수 탐지 및 히트맵 | BM25+Vector RRF 하이브리드 자연어 검색 |

| 리포트 Export / Import | PC LAN 연동 | PC 로컬 LLM & BYOK |
| :---: | :---: | :---: |
| ![데스크톱 내보내기/가져오기](docs/screenshots/readme/desktop_export_import.png) | ![데스크톱 LAN 연동](docs/screenshots/readme/desktop_pairing.png) | ![데스크톱 로컬 LLM](docs/screenshots/readme/desktop_llm.png) |
| 4종 CSV·XLSX 가져오기 및 리포트 내보내기 | 사설망(`42817`) 기반 모바일–PC 동기화 | 로컬 Ollama 및 선택적 BYOK 설정 |

### 태블릿 (`834×1194`) & 다크 모드

| 태블릿 적응형 레일 (`834×1194`) | 데스크톱 다크 모드 (`1440×900`) |
| :---: | :---: |
| ![태블릿 레일](docs/screenshots/readme/tablet_rail.png) | ![데스크톱 다크 모드](docs/screenshots/readme/desktop_dark.png) |
| 중간 화면폭에서 좌측 `NavigationRail` 자동 전환 | 눈의 피로를 줄이는 다크 테마 및 설정 화면 |

### 모바일 (`390×844`)

| 모바일 홈 | 3초 빠른 기록 | 캘린더 |
| :---: | :---: | :---: |
| ![모바일 홈](docs/screenshots/readme/mobile_home.png) | ![모바일 빠른 기록](docs/screenshots/readme/mobile_quick_capture.png) | ![모바일 캘린더](docs/screenshots/readme/mobile_calendar.png) |
| 5탭 하단 내비게이션과 요약 카드 | 어디서든 즉시 일과·지출·메모 입력 | 모바일 월간 일정 및 할일·루틴 확인 |

| 가계부 · 통계 | 설정 & 데이터 주권 | 모바일 다크 모드 |
| :---: | :---: | :---: |
| ![모바일 가계부](docs/screenshots/readme/mobile_ledger.png) | ![모바일 설정](docs/screenshots/readme/mobile_settings.png) | ![모바일 다크 모드](docs/screenshots/readme/mobile_dark.png) |
| 모바일 통합 가계부 및 지출 분석 | PIN 잠금·암호화 백업·로컬 데이터 관리 | 모바일 환경 다크 테마 지원 |
