# Tday · Figma 디자인 (Material 3 / Flutter)

- **원본 Figma**: https://www.figma.com/design/ClHEb5ARFz4UTAjEGiOpG7/Tday
- **기준 문서**: [docs/SCREEN_SPEC.md (dev 브랜치)](https://github.com/BYHadong/Tday/blob/dev/docs/SCREEN_SPEC.md)
- **스타일**: Material 3 · Primary 하늘색(Sky) + 파스텔 보조색 · Noto Sans KR · Material Symbols Rounded
- PNG는 모두 2x 해상도로 내보냈습니다. 수정은 Figma에서 하고, 여기 PNG는 다시 내보내 갱신합니다.

## 폴더 구성

| 폴더 | 내용 |
| :--- | :--- |
| `foundations/` | 커버, 컬러·타입 스케일(Foundations), 공통 컴포넌트 |
| `mobile/` | Mobile 390×844 — SCR-001 ~ SCR-011 |
| `mobile-dark/` | 다크 모드 — 홈, 타임라인, 가계부, 캘린더, 통계, 설정 |
| `pc/` | PC 1440×900 — SCR-002, 003, 005, 008, 012 (Web은 지원하지 않음) |
| `states/` | Empty / Loading / Offline / Error 상태, 중복 결제 병합 모달, 3초 퀵 캡처 시트 |
| `tokens.json` | 컬러(Light/Dark), 파스텔 확장색, radius, spacing, 타입 스케일, elevation |

## 화면 목록

| ID | 화면 | Mobile | PC |
| :--- | :--- | :---: | :---: |
| SCR-001 | 온보딩 & 권한 안내 | ✅ | — |
| SCR-002 | PC 페어링 & 동기화 진단 | ✅ | ✅ |
| SCR-003 | 홈 대시보드 | ✅ (+Dark) | ✅ |
| SCR-004 | 작성 & 타임라인 편집 | ✅ (+Dark) | — |
| SCR-005 | 가계부 & 구독 관리 | ✅ (+Dark) | ✅ |
| SCR-006 | 캘린더 & 리마인드 | ✅ (+Dark) | — |
| SCR-007 | 통계 & 3축 교차 분석 | ✅ (+Dark) | — |
| SCR-008 | 로컬 AI 검색 · 회고 | ✅ | ✅ |
| SCR-009 | 리포트 내보내기 & 가져오기 | ✅ | — |
| SCR-010 | 설정 & 데이터 주권 | ✅ (+Dark) | — |
| SCR-011 | 카테고리 관리 | ✅ | — |
| SCR-012 | 로컬 LLM & BYOK | — | ✅ |

## 3초 빠른 기록 버튼 (FAB 사용 중지)

- FAB는 쓰지 않습니다. **3초 빠른 기록**은 상단 바의 `IconButton/quick-capture`(아이콘 `note_add`, 툴팁 "3초 빠른 기록")에서 엽니다.
- 위치: 모바일은 화면 제목 바로 뒤(캘린더·설정은 맨 오른쪽), PC는 상단 유틸리티 바의 알림 버튼 왼쪽.
- 빠른 기록 시트와 일과·지출 입력 시트는 하단 내비게이션 바 위를 덮어 열립니다 (`useRootNavigator: true`).
- Components 페이지의 `FAB`, `Extended FAB` 컴포넌트는 사용 중지 표시만 남겨 두었습니다.

## Flutter 적용 가이드

- **ColorScheme**: `tokens.json`의 `color` 키 이름이 Flutter `ColorScheme` 필드명과 같습니다. Light/Dark 두 개의 `ColorScheme`을 만들어 `ThemeData(useMaterial3: true, colorScheme: …)`에 넣습니다.
- **파스텔 확장색**: `extension` 값(sky, mint, lavender, peach, pink, lemon, coral, onPastel, success, warning, chart*)은 `ThemeExtension<TdayColors>`로 정의해 카테고리 Pill·차트에 사용합니다.
- **선택 상태 색**: M3 기본값(secondaryContainer) 대신 하늘색 `primaryContainer`를 씁니다.
  `navigationBarTheme.indicatorColor`, `navigationDrawerTheme.indicatorColor`, `segmentedButtonTheme`, `chipTheme.selectedColor`에 지정하세요.
- **타이포**: `TextTheme` 15단계를 Noto Sans KR로 구성합니다. 금액·시간 숫자는 `FontFeature.tabularFigures()`를 적용합니다.
- **아이콘**: Material Symbols Rounded → `Icons.xxx_rounded` 또는 `material_symbols_icons` 패키지를 씁니다.
- **Shape**: Card 16, Chip 8, Dialog·BottomSheet 28, Pill/SearchBar full.
- **위젯 매핑**: NavigationBar(모바일) · NavigationDrawer(PC 240px) · SegmentedButton · FilterChip · Card.outlined · FilledButton / FilledButton.tonal / OutlinedButton / TextButton · Switch · Checkbox · SearchBar · ModalBottomSheet · AlertDialog · DataTable

> 참고: Primary `#0B7FC0`와 흰 글자의 대비는 약 4.4:1이라 WCAG AA(4.5:1)에 조금 못 미칩니다.
> 작은 버튼 텍스트가 문제가 되면 Primary를 `#0A78B5` 정도로 한 단계 낮추세요.
