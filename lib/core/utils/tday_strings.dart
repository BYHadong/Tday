/// Localized UI labels supporting Korean (`ko`) and English (`en`).
class TdayStrings {
  const TdayStrings({this.languageCode = 'ko'});

  final String languageCode;

  bool get isEnglish => languageCode == 'en';

  String get home => isEnglish ? 'Home' : '홈';
  String get timeline => isEnglish ? 'Timeline' : '타임라인';
  String get ledger => isEnglish ? 'Ledger' : '가계부';
  String get calendar => isEnglish ? 'Calendar' : '캘린더';
  String get stats => isEnglish ? 'Stats' : '통계';
  String get search => isEnglish ? 'AI Search' : 'AI 검색';
  String get settings => isEnglish ? 'Settings' : '설정';
  String get quickCapture => isEnglish ? '3s Quick Note' : '3초 빠른 기록';
  String get save => isEnglish ? 'Save' : '저장';
  String get cancel => isEnglish ? 'Cancel' : '취소';
  String get revert => isEnglish ? 'Revert' : '되돌리기';
}
