# Tday 클라우드 연동 설정 가이드 (Google & Microsoft OAuth)

이 문서는 Tday의 Google(Drive 백업, Calendar, Tasks, Gmail 일정 추천) 및 Microsoft(OneDrive 백업) 연동을 위한 OAuth 클라이언트 발급과 실행 방법을 설명합니다.

## 1. Google Cloud Platform (GCP) 설정

1. [Google Cloud Console](https://console.cloud.google.com/)에서 프로젝트를 생성하거나 선택합니다.
2. **API 및 서비스 → 라이브러리**에서 아래 API를 모두 사용 설정합니다:
   - Google Drive API (`drive.file`)
   - Google Calendar API (`calendar.events`, `calendar.calendarlist.readonly`)
   - Google Tasks API (`tasks`)
   - Gmail API (`gmail.readonly`)
3. **OAuth 동의 화면** 구성:
   - 앱 이름, 사용자 지원 이메일 입력
   - 범위(Scopes)에 위 API 범위 및 `openid`, `email`, `profile` 추가
   - **중요**: `gmail.readonly`는 제한된 범위(Restricted Scope)이므로 앱이 테스트 모드일 때 **테스트 사용자**에 본인 Google 계정을 반드시 등록해야 합니다.
4. **사용자 인증 정보 → OAuth 클라이언트 ID 만들기**:
   - **데스크톱 앱 (Windows)**:
     - 애플리케이션 유형: **데스크톱 앱**
     - 발급된 **클라이언트 ID**와 **클라이언트 보안 비밀번호(Client Secret)**를 기록합니다.
   - **Android**:
     - 애플리케이션 유형: **Android** (패키지 이름 `com.byhadong.tday`, SHA-1 인증서 지문 등록)
     - 추가로 `google_sign_in` v7의 `serverClientId`로 사용할 **웹 애플리케이션** 유형 클라이언트 ID를 하나 더 생성해 기록합니다.

## 2. Microsoft Azure (Entra ID) 앱 등록

1. [Azure Portal](https://portal.azure.com/) → **Microsoft Entra ID → 앱 등록 → 새 등록**.
2. 지원되는 계정 유형: **모든 조직 디렉터리의 계정 및 개인 Microsoft 계정**.
3. 리디렉션 URI 등록:
   - **모바일 및 데스크톱 애플리케이션**:
     - `http://localhost` (Windows 데스크톱 루프백용)
     - `com.byhadong.tday://oauth` (Android `flutter_web_auth_2`용)
4. **API 사용 권한**:
   - Microsoft Graph → 위임된 권한: `Files.ReadWrite.AppFolder`, `offline_access`, `User.Read`
5. 개요 페이지의 **애플리케이션(클라이언트) ID**를 기록합니다. (퍼블릭 클라이언트이므로 Client Secret 불필요)

## 3. 실행 시 `--dart-define` 전달 방법

```powershell
flutter run -d windows `
  --dart-define=TDAY_GOOGLE_DESKTOP_CLIENT_ID=<desktop-client-id> `
  --dart-define=TDAY_GOOGLE_DESKTOP_CLIENT_SECRET=<desktop-client-secret> `
  --dart-define=TDAY_MS_CLIENT_ID=<ms-client-id>
```

Android 빌드 시에는 `TDAY_GOOGLE_SERVER_CLIENT_ID=<web-client-id>`와 `TDAY_MS_CLIENT_ID`를 전달합니다.

앱 내 **설정 → 계정 연동 → 고급: OAuth 클라이언트 설정**에서도 동일한 값을 직접 입력해 덮어쓸 수 있습니다(Client Secret은 `SecretStore`에 암호화 저장).

## 4. Fake Cloud 로컬 테스트 모드

실제 클라우드 계정 없이 테스트하려면 fake 서버를 실행하고 `TDAY_FAKE_CLOUD`를 지정합니다:

```powershell
dart run tool/fake_cloud/server.dart --port 8781
flutter run -d windows --dart-define=TDAY_PROFILE=auth --dart-define=TDAY_FAKE_CLOUD=http://127.0.0.1:8781
```
