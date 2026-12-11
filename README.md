# Tday

**"Capture Light on Mobile, Synthesize Deep on PC"** — 100% 로컬 프라이버시 기반 올인원 AI 라이프로그 · 가계부 · 일정 관리 앱.

외부 클라우드 서버로 개인 데이터를 전송하지 않고, 모바일(Android)에서 가볍게 수집한 알림·위치·메모·영수증을 Wi-Fi LAN을 통해 PC 로컬 LLM 허브(Ollama 등)와 동기화하여 시간·지출·습관 3축 교차 분석 및 자연어 RAG 회고를 제공합니다.

---

## 시스템 아키텍처

```text
[Android Edge Collector]  <--- Wi-Fi LAN (mDNS + TLS/HTTPS) --->  [PC Local LLM Hub]
  - NotificationListenerService                                     - Ollama (127.0.0.1:11434)
  - Geofencing / Activity                                           - Hybrid BM25 + Cosine RRF RAG
  - 3초 빠른 기록 & 로컬 백업                                         - 3축 교차 분석 & Excel/CSV 파서
```

- **100% 로컬 처리**: 외부 서버 통신·분석 SDK·광고 SDK 없음 (BYOK 외부 LLM은 명시적 사용자 동의 설정 시에만 허용).
- **원본 보호 (`SourceVersion`)**: AI 초안(`aiDraft`)이 사용자 수정(`userEdited`)을 절대 덮어쓰지 않으며, `ChangeLog` 기반 되돌리기와 소프트 삭제(Tombstone)를 지원합니다.

---

## 핵심 기능 (`F-01` ~ `F-05`)

- **F-01 타임라인 & 3초 빠른 기록**: 분 단위 UTC 활동 블록, 자정(`00:00`) 넘김 분할 계산, 알림 트레이 연결, 루틴 템플릿 적용.
- **F-02 가계부 & 구독 관리**: `int` 최소 단위(KRW) 금액 처리, 1:N 활동-결제 연결, 취소/환불/더치페이(`내 부담금`), 저신뢰 AI 파싱 검토 배너, 중복 결제 병합, 카테고리별 예산 진행률.
- **F-03 캘린더 & 리마인드**: 월간/주간 뷰, `할일(Todo) | 예정(Schedule) | 습관(Habit)` 관리, AI 예약 초안 승인, 완료 항목 타임라인 변환.
- **F-04 통계 · AI 검색 · 내보내기/가져오기**: 시간 × 지출 × 습관 3축 누수 인사이트, 요일×시간 히트맵, 하이브리드 RAG 검색, Obsidian Markdown / CSV / HTML 리포트 내보내기 및 `.xlsx`/`.csv` 가져오기.
- **F-05 설정 · 카테고리 · 로컬 AI**: 테마(`Light / Dark / 시스템`), 로컬 스냅샷 백업/복원, 2단계 전체 삭제, 계층형 카테고리 관리, 로컬 LLM 및 BYOK 설정.

---

## 화면 구성 (`SCR-001` ~ `SCR-012`)

| ID | 화면 | 경로 |
| :--- | :--- | :--- |
| `SCR-001` | 온보딩 | `#/onboarding` |
| `SCR-002` | 기기 페어링 (QR / LAN) | `#/pairing` |
| `SCR-003` | 홈 대시보드 | `#/home` |
| `SCR-004` | 타임라인 & 빠른 기록 | `#/timeline` |
| `SCR-005` | 가계부 & 구독/예산 | `#/ledger` |
| `SCR-006` | 캘린더 & 리마인드 | `#/calendar` |
| `SCR-007` | 통계 & 3축 교차 분석 | `#/stats` |
| `SCR-008` | 로컬 AI 검색/회고 | `#/search` |
| `SCR-009` | 리포트 내보내기 & 가져오기 | `#/export` |
| `SCR-010` | 설정 & 로컬 백업 | `#/settings` |
| `SCR-011` | 카테고리 관리 | `#/categories` |
| `SCR-012` | AI 모델 설정 | `#/llm` |

스크린샷은 [`docs/screenshots/`](docs/screenshots/)에서 확인할 수 있습니다.

---

## 기술 스택 & 폴더 구조

- **Framework**: Flutter 3.50.x / Dart `^3.14.3` (`package:material_ui` 기반 Material 3, Sky + Pastel 디자인 토큰)
- **Adaptive Shell**: `< 600` 모바일 5탭 `NavigationBar` / `600..1023` 태블릿 72px `NavigationRail` / `>= 1024` 데스크톱 240px `NavigationDrawer`

```text
lib/
  main.dart                 # 앱 진입점
  app/                      # TdayApp, TdayRouter, TdayShell
  theme/                    # TdayTheme, TdayColorSchemes, TdayColors, TdaySpace, TdayRadius, TdayTypography
  core/
    domain/                 # 순수 Dart 불변 도메인 모델
    utils/                  # Clock, KRW 포맷터, 자정 분할, XLSX/CSV 파서, 리포트 포맷터, HybridSearchEngine
    data/                   # TdayStore (ChangeNotifier) & 한국어 시드 데이터
    widgets/                # 공용 Material 3 위젯
    platform/               # Android 브릿지, LAN 동기화, 로컬 백업, 로컬 LLM 서비스
  features/                 # home, timeline, ledger, calendar, insights, search, export_import, settings, onboarding, pairing
android/                    # Kotlin NotificationListenerService & MethodChannel
```

---

## 실행 · 테스트 · 빌드

```powershell
# 의존성 설치
flutter pub get

# 포맷 및 정적 분석
dart format --output=none --set-exit-if-changed lib test
flutter analyze

# 전체 테스트 실행
flutter test

# 웹 / Windows 디버그 빌드
flutter build web --debug
flutter build windows --debug
```

## 기획 문서

- [프로젝트 기획서 (`docs/PROJECT_PLAN.md`)](docs/PROJECT_PLAN.md)
- [화면 명세서 (`docs/SCREEN_SPEC.md`)](docs/SCREEN_SPEC.md)
