# Tday · Figma 디자인 (Material 3 / Flutter · v0.2.5 · Wear v0.1.1)

- **원본 Figma**: https://www.figma.com/design/ClHEb5ARFz4UTAjEGiOpG7/Tday
- **기준 구현**: `dev` 브랜치 Flutter v0.2.5 (`2a58010`) · `watch-app` 브랜치 Wear OS v0.1.1 (`260a186`)

## v0.2.5 · Wear OS v0.1.1 프론트엔드 동기화 반영 사항

- **Wear OS v0.1.1 (`FLOW 8`, `146:652`)**: `W-02`/`W-04` 원형 전송 진행률(`보낸 파일 N / 전체 M`, `남은 K개`), `/voice/ack` (`integrityVerified: true`) 직후 `.opus.enc` 즉시 제로 와이프 삭제, Phone VAD 3상태 바통 패스(`OFF` / `ARMED_STANDBY` / `RECORDING`).
- **설정 & 데이터 주권 (`SCR-010`)**: 일일 스냅샷 보관 개수 기본값 **`무제한` (0)** 및 모바일 **3단계 수면 자동 감지** 안내 반영.
- **계정 연동 (`SCR-013`)**: 로컬 OAuth 토큰이 없는 경우 **`미연결`** / **`로그인 필요 · 계정 연결`**으로 진실하게 표시.
- **가계부 (`SCR-005`)**: 중복 `12월만` 기간 드롭다운을 **`카테고리: 전체 ⌄`** 풀 아이콘 다이얼로그로 대체.
- **AI 3초 빠른 기록 (`MODAL-01` / `MODAL-M01`)**: `자동 분류 카테고리`에서 **`로컬 LLM 신뢰도 96%`** 바 제거.
- 모든 기존 프로토타입 `reactions` **100% 보존** 확인 완료.
- **스타일**: Tday 브랜드 · Primary 하늘색(Sky) + 파스텔 보조색 + Luminous Authoring/Tab 토큰 · Noto Sans KR · Material Symbols Rounded
- **레이아웃/컴포넌트 구조**: 일관된 8px 모서리(`Button`, `Nav Indicator`, `Input`), 12px 카드(`Card`), 16px 모달(`Dialog`/`BottomSheet`), 999px 플로팅 필(`TdayPillTabBar`, `TdayAiQuickCaptureButton`, `SearchBar`), ReactBits `timeline-2` (PC 4열 수평 타임라인) & `timeline-3` (모바일 시간 슬롯 룰러) 적용.

## v0.2.4 프론트엔드 동기화 반영 사항

- **통합 셸 & 네비게이션**: PC `240px` `NavigationDrawer`(활성 좌측 `3px` Sky 바 + `100% 로컬 처리` 카드) + `72px` `_DesktopTopUtilityBar`(`268px` `Ctrl K` 검색 필 + `LAN 연결됨` 필 + `✦ AI 빠른 작성`), 모바일 `TdayBrandHeader` + `✦ AI 작성` + `🔍` 상단 바 + 5탭 하단 `NavigationBar`.
- **TdayPillTabBar**: `#EDF3F9` 트랙 위 Sky→Lavender 그라데이션 테두리의 플로팅 필 탭 바(가계부·캘린더·통계·카테고리·설정).
- **가계부 v0.2.4 (`SCR-005` / `005B` / `005C`)**: `TdayLedgerOverviewHeroCard`(월 스테퍼, 전월 대비, Top-3 카테고리 비율 바, 접이식/확장형 지출 캘린더 스트립) + `LedgerExpenseFilterStrip` + `LedgerDateGroupedFeed`, 월간/연간 분리 3-KPI 구독 뷰, 4-KPI(`목표 예산 / 누적 지출 / 받을 돈 / 갚을 돈`) 정산·예산 뷰.
- **설정·연동·AI (`SCR-010` / `012` / `013`)**: PC 설정에서는 모바일 권한 카드를 제외하고, 모바일 설정에는 `MobilePermissionsSectionCard`(알림 표시, `NotificationListener`, 백그라운드 체류 위치, 절전 제외)를 포함. 계정 연동은 `Google Workspace` 4종 + `Cloud & AI` 그리드로 통일. LLM 설정은 `Gemma 4` / `Qwen 3.5` 추천 모델 + Ollama 런타임 + BYOK 카드로 구성.
- **작성 모달 & 커맨드 팔레트 (`MODAL-01`..`06`, `MODAL-CMD`)**: Luminous Light `TdayAuthoringShell`과 전역 `Ctrl+K` 커맨드 팔레트(`102:802`).

## 폴더 구성

| 폴더 | 내용 |
| :--- | :--- |
| `foundations/` | 커버, 컬러·타입 스케일(Foundations), 공통 컴포넌트 |
| `mobile/` | Mobile 390×844 — SCR-000 ~ SCR-014 (FLOW 1~5) |
| `mobile-dark/` | 다크 모드 — 홈, 타임라인, 가계부, 구독, 캘린더, 통계, 설정, 계정 연동 |
| `pc/` | PC 1440×900 — PC FLOW 1~5 (사이드바 탭, 캘린더, 가계부, 설정 허브, `MODAL-01`..`06` & `MODAL-CMD`) |
| `states/` | Empty / Loading / Offline / Error 상태, 중복 결제 병합 모달, 카드형 작성 시트 |
| `tokens.json` | 컬러(Light/Dark), 파스텔·Authoring·PillTabBar 확장색, radius, spacing, 타입 스케일, elevation |
