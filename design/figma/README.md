# Tday · Figma 디자인 (Material 3 / Flutter)

- **원본 Figma**: https://www.figma.com/design/ClHEb5ARFz4UTAjEGiOpG7/Tday
- **기준 문서**: [docs/SCREEN_SPEC.md (dev 브랜치)](https://github.com/BYHadong/Tday/blob/dev/docs/SCREEN_SPEC.md)
- **스타일**: Tday 브랜드 · Primary 하늘색(Sky) + 파스텔 보조색 100% 보존 · Noto Sans KR · Material Symbols Rounded
- **레이아웃/컴포넌트 구조**: 일관된 8px 모서리(`Button`, `SegmentedButton`, `Nav Indicator`, `Input`), 12px 카드(`Card`), 16px 모달(`Dialog`/`BottomSheet`), 1.5x/1.35x 행간, Bold(700) 헤딩, ReactBits `timeline-2` (PC 4열 수평 타임라인) & `timeline-3` (모바일 시간 슬롯 룰러) 적용.

## 폴더 구성

| 폴더 | 내용 |
| :--- | :--- |
| `foundations/` | 커버, 컬러·타입 스케일(Foundations), 공통 컴포넌트 |
| `mobile/` | Mobile 390×844 — SCR-000 ~ SCR-014 (FLOW 1~7) |
| `mobile-dark/` | 다크 모드 — 홈, 타임라인, 가계부, 구독, 캘린더, 통계, 설정, 계정 연동 |
| `pc/` | PC 1440×900 — PC FLOW 1~5 (사이드바 탭, 캘린더, 가계부, 설정 허브, 600px 모달) |
| `states/` | Empty / Loading / Offline / Error 상태, 중복 결제 병합 모달, 카드형 작성 시트 |
| `tokens.json` | 컬러(Light/Dark), 파스텔 확장색, radius, spacing, 타입 스케일, elevation |

## 화면 목록

| ID | 화면 | Mobile | PC |
| :--- | :--- | :---: | :---: |
| SCR-000 | PIN 잠금 | ✅ | — |
| SCR-001 | 온보딩 & 권한 안내 | ✅ | — |
| SCR-002 | PC 페어링 & 동기화 진단 | ✅ (+QR) | ✅ |
| SCR-003 | 홈 대시보드 (`timeline-2` / `timeline-3`) | ✅ (+Dark) | ✅ |
| SCR-004 | 작성 & 타임라인 편집 (`timeline-2` / `timeline-3`) | ✅ (+Dark) | ✅ |
| SCR-005 / 005B / 005C | 가계부 · 구독(월간/연간) · 정산/예산 | ✅ (+Dark) | ✅ |
| SCR-006 / 006A / 006C | 캘린더 · 할 일 · 루틴 | ✅ (+Dark) | ✅ |
| SCR-007 | 통계 & 3축 교차 분석 | ✅ (+Dark) | ✅ |
| SCR-008 | 로컬 AI 검색 · 회고 | ✅ | ✅ |
| SCR-009 | 리포트 내보내기 & 가져오기 | ✅ | — |
| SCR-010 | 설정 & 데이터 주권 | ✅ (+Dark) | ✅ |
| SCR-011 | 카테고리 관리 | ✅ | ✅ |
| SCR-012 | 로컬 LLM & BYOK | ✅ | ✅ |
| SCR-013 | 계정 연동 (Google 멀티셀렉트 · Microsoft) | ✅ (+Dark) | ✅ |
| SCR-014 | 클라우드 백업 & 복원 | ✅ | — |
| MODAL-01 / 02 / 05 | 카드형 통합 작성 (3초 기록 / 일정·루틴 / 구독) | ✅ | ✅ |

## 3초 빠른 기록 버튼 (AI Quick Capture CTA)

- FAB는 쓰지 않습니다. **3초 빠른 기록**은 상단 바 / 사이드바의 **AI Quick Capture CTA** (`[✦ AI 빠른 작성]` PC / `[✦ AI 작성]` Mobile, 툴팁 `"3초 빠른 기록"`)에서 엽니다.
- 빠른 기록 시트와 일과·지출 입력 시트는 하단 내비게이션 바 위를 덮어 열립니다 (`useRootNavigator: true`).

## Flutter 적용 가이드

- **ColorScheme**: `tokens.json`의 `color` 키 이름이 Flutter `ColorScheme` 필드명과 같습니다. 기존 Light/Dark `ColorScheme`과 `TdayColors` hex 값은 100% 유지합니다.
- **타이포**: `TextTheme` 15단계를 Noto Sans KR로 구성하고, 금액·시간·퍼센트 숫자는 `FontFeature.tabularFigures()`(`.tabular`)를 적용합니다.
- **Shape**: `xs=4`, `sm=6`, `md=8` (버튼·입력·SegmentedButton·Nav 인디케이터), `lg=12` (카드), `xl=16` (다이얼로그·바텀시트), `full=999` (AI CTA·검색바).
