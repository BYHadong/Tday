<#
.SYNOPSIS
  Builds the Tday release apps (Android APK + Windows desktop) and publishes
  them together as one GitHub release.

.DESCRIPTION
  One command for "build the apps and put them on GitHub so they can be downloaded":
    1. Checks gh login, that the current commit is pushed to origin, and (for
       Android) that android/key.properties exists (release signing, never committed).
    2. Builds each platform:
         android -> flutter build apk --release, then verifies the APK is
                    signed with the upload key, not the debug key.
         windows -> flutter build windows --release, zipped with tday.exe,
                    the DLLs and data/ at the zip root.
    3. Creates a GitHub release (marked Latest) with
       Tday-android-<tag>.apk and Tday-windows-<tag>.zip, install notes and
       SHA-256 checksums.

  The tag defaults to the latest release tag with its last number bumped
  (v0.1.1 -> v0.1.2, v0.1 -> v0.1.1). The release points at the current commit.

  Run it from a normal terminal: Gradle may fail inside restricted agent shells
  with "Unable to establish loopback connection".

.EXAMPLE
  ./tool/release.ps1
  ./tool/release.ps1 -Tag v0.2.0
  ./tool/release.ps1 -Platform android      # Android only
  ./tool/release.ps1 -DryRun                # build + checks only, publishes nothing
#>
param(
  # Release tag, e.g. v0.2.0. Default: bump the latest release tag.
  [string]$Tag,
  # Platforms to build and publish.
  [ValidateSet('android', 'windows')][string[]]$Platform = @('android', 'windows'),
  # Optional dart-define JSON file (e.g. dart_defines.local.json).
  [string]$DefinesFile = 'dart_defines.local.json',
  # Optional markdown file inserted under "## 새로운 기능".
  [string]$ChangelogFile,
  # Optional Wear OS APK path (e.g. from watch-app :wear:assembleRelease) to include in the release.
  [string]$WearApkPath,
  # Build and check everything, but do not create the GitHub release.
  [switch]$DryRun
)

# 'Continue', not 'Stop': in Windows PowerShell 5.1 a native command that
# writes to a redirected stderr (gh, git) would otherwise abort the script.
# Every native call checks $LASTEXITCODE instead; cmdlets use -ErrorAction Stop.
$ErrorActionPreference = 'Continue'
$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $repoRoot

function Stop-Release([string]$Message) {
  Write-Host "ERROR: $Message" -ForegroundColor Red
  exit 1
}

function Get-NextTag {
  $latest = gh release view --json tagName --jq '.tagName' 2>$null
  if ($LASTEXITCODE -ne 0 -or -not $latest) { return 'v0.1.0' }
  if ($latest -notmatch '^v(\d+(\.\d+)*)$') {
    Stop-Release "Latest release tag '$latest' is not like vX.Y.Z; pass -Tag."
  }
  $parts = $Matches[1].Split('.')
  if ($parts.Count -lt 3) { return "v$($Matches[1]).1" }
  $parts[$parts.Count - 1] = [string]([int]$parts[$parts.Count - 1] + 1)
  return 'v' + ($parts -join '.')
}

function Get-ApkSignerDn([string]$Apk) {
  $sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk\build-tools'
  $buildTools = Get-ChildItem $sdk -Directory -ErrorAction SilentlyContinue |
    Sort-Object { [version]($_.Name -replace '[^\d.]', '') } |
    Select-Object -Last 1
  if (-not $buildTools) { return $null }
  if (-not $env:JAVA_HOME) {
    $jdkLine = flutter config --list | Select-String 'jdk-dir:\s*(.+)$'
    if ($jdkLine) { $env:JAVA_HOME = $jdkLine.Matches[0].Groups[1].Value.Trim() }
  }
  $out = & (Join-Path $buildTools.FullName 'apksigner.bat') verify --print-certs $Apk 2>$null
  $dnLine = $out | Select-String 'certificate DN:\s*(.+)$' | Select-Object -First 1
  if ($dnLine) { return $dnLine.Matches[0].Groups[1].Value.Trim() }
  return $null
}

function Get-AabSignerInfo([string]$Aab) {
  if (-not $env:JAVA_HOME) {
    $jdkLine = flutter config --list | Select-String 'jdk-dir:\s*(.+)$'
    if ($jdkLine) { $env:JAVA_HOME = $jdkLine.Matches[0].Groups[1].Value.Trim() }
  }
  $jarsigner = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin\jarsigner.exe' } else { 'jarsigner' }
  $out = & $jarsigner -verify -verbose -certs $Aab 2>$null
  if ($LASTEXITCODE -ne 0) { return @{ Verified = $false; Info = 'jarsigner verify failed' } }
  $signedBy = $out | Select-String '^\s*X\.509,\s*(.+)$' | Select-Object -First 1
  $info = if ($signedBy) { $signedBy.Matches[0].Groups[1].Value.Trim() } else { 'jar verified' }
  return @{ Verified = $true; Info = $info }
}

function Build-Android([string]$OutDir, [string[]]$ExtraArgs) {
  # Out-Host keeps build logs on screen and out of the function's return value.
  flutter build apk --release @ExtraArgs | Out-Host
  if ($LASTEXITCODE -ne 0) { Stop-Release 'flutter build apk --release failed.' }
  $builtApk = 'build/app/outputs/flutter-apk/app-release.apk'
  if (-not (Test-Path $builtApk)) { Stop-Release "Build output $builtApk not found." }

  $dn = Get-ApkSignerDn $builtApk
  if (-not $dn) {
    Write-Host 'WARNING: could not read the APK certificate (apksigner not found).' -ForegroundColor Yellow
  } elseif ($dn -match 'Android Debug') {
    Stop-Release "APK is signed with the debug key ($dn)."
  } else {
    Write-Host "APK signed by: $dn" -ForegroundColor Green
  }

  $apkPath = Join-Path $OutDir "Tday-android-$Tag.apk"
  Copy-Item $builtApk $apkPath -Force -ErrorAction Stop

  flutter build appbundle --release @ExtraArgs | Out-Host
  if ($LASTEXITCODE -ne 0) { Stop-Release 'flutter build appbundle --release failed.' }
  $builtAab = 'build/app/outputs/bundle/release/app-release.aab'
  if (-not (Test-Path $builtAab)) { Stop-Release "Build output $builtAab not found." }

  $aabSig = Get-AabSignerInfo $builtAab
  if (-not $aabSig.Verified) {
    Stop-Release "AAB signature verification failed ($($aabSig.Info))."
  } elseif ($aabSig.Info -match 'Android Debug') {
    Stop-Release "AAB is signed with the debug key ($($aabSig.Info))."
  } else {
    Write-Host "AAB signed by: $($aabSig.Info)" -ForegroundColor Green
  }

  $aabPath = Join-Path $OutDir "Tday-android-$Tag.aab"
  Copy-Item $builtAab $aabPath -Force -ErrorAction Stop
  return $apkPath
}

function Build-Windows([string]$OutDir, [string[]]$ExtraArgs) {
  flutter build windows --release @ExtraArgs | Out-Host
  if ($LASTEXITCODE -ne 0) { Stop-Release 'flutter build windows --release failed.' }
  $releaseDir = 'build/windows/x64/runner/Release'
  if (-not (Test-Path (Join-Path $releaseDir 'tday.exe'))) {
    Stop-Release "Build output $releaseDir/tday.exe not found."
  }

  # Zip the folder contents (tday.exe, DLLs, data/) at the zip root.
  $zipPath = Join-Path $OutDir "Tday-windows-$Tag.zip"
  if (Test-Path $zipPath) { Remove-Item $zipPath -Force -ErrorAction Stop }
  Compress-Archive -Path (Join-Path $releaseDir '*') -DestinationPath $zipPath -ErrorAction Stop

  # Build self-contained per-user setup EXE (shortcuts + startup --minimized tray mode).
  $setupPath = Join-Path $OutDir "Tday-windows-setup-$Tag.exe"
  if (Test-Path $setupPath) { Remove-Item $setupPath -Force -ErrorAction Stop }
  $ver = $Tag.TrimStart('v')
  & (Join-Path $PSScriptRoot 'build_windows_installer.ps1') `
    -ReleaseDir $releaseDir `
    -OutputExe $setupPath `
    -Version $ver | Out-Host
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $setupPath)) {
    Stop-Release 'build_windows_installer.ps1 failed.'
  }

  return @($setupPath, $zipPath)
}

# 1. Checks -----------------------------------------------------------------
$buildAndroid = $Platform -contains 'android'
$buildWindows = $Platform -contains 'windows'

if ($buildAndroid -and -not (Test-Path 'android/key.properties')) {
  Stop-Release 'android/key.properties is missing; the APK would be debug-signed.'
}
gh auth status *> $null
if ($LASTEXITCODE -ne 0) { Stop-Release 'gh is not logged in. Run: gh auth login' }

$commit = (git rev-parse HEAD).Trim()
git fetch origin --quiet 2>$null
if ($LASTEXITCODE -ne 0) { Stop-Release 'git fetch origin failed.' }
$onRemote = git branch -r --contains $commit
if (-not $onRemote) {
  Stop-Release "Commit $($commit.Substring(0, 7)) is not on GitHub yet. Push it first."
}
if (git status --porcelain --untracked-files=no) {
  Write-Host 'WARNING: uncommitted changes will be in the build but not in the tagged commit.' -ForegroundColor Yellow
}

if (-not $Tag) { $Tag = Get-NextTag }
if ($Tag -notmatch '^v\d+(\.\d+)*$') { Stop-Release "Tag '$Tag' must look like v1.2.3." }
gh release view $Tag *> $null
if ($LASTEXITCODE -eq 0) { Stop-Release "Release $Tag already exists. Pass another -Tag." }
Write-Host "Release tag: $Tag  (commit $($commit.Substring(0, 7)), platforms: $($Platform -join ', '))" -ForegroundColor Cyan

# 2. Build -------------------------------------------------------------------
$buildName = $Tag.TrimStart('v')
$verParts = $buildName.Split('.')
while ($verParts.Count -lt 3) { $verParts += '0' }
$buildName = ($verParts[0..2]) -join '.'
[int]$commitCount = (git rev-list --count HEAD).Trim()
# :app uses the 1xxxx versionCode band (Play Console monotonic > 54; :wear uses 2xxxx).
$buildNumber = if ($commitCount -lt 10000) { 10000 + $commitCount } else { $commitCount }

$flutterArgs = @(
  "--build-name=$buildName",
  "--build-number=$buildNumber",
  "--dart-define=TDAY_APP_VERSION=$buildName"
)
if ($DefinesFile -and (Test-Path $DefinesFile)) {
  Write-Host "Using dart defines from $DefinesFile" -ForegroundColor Cyan
  $flutterArgs += "--dart-define-from-file=$DefinesFile"
} else {
  Write-Host "WARNING: $DefinesFile not found; Google/OneDrive OAuth will be unconfigured in this build." -ForegroundColor Yellow
}

$outDir = 'build/release'
New-Item -ItemType Directory -Force $outDir -ErrorAction Stop | Out-Null
$assets = @()
if ($buildAndroid) { $assets += Build-Android $outDir $flutterArgs }
if ($buildWindows) { $assets += Build-Windows $outDir $flutterArgs }
if ($WearApkPath) {
  if (-not (Test-Path $WearApkPath)) { Stop-Release "Wear APK not found: $WearApkPath" }
  $wearDn = Get-ApkSignerDn $WearApkPath
  if ($wearDn -and $wearDn -match 'Android Debug') {
    Stop-Release "Wear APK is signed with the debug key ($wearDn)."
  }
  if ($wearDn) { Write-Host "Wear APK signed by: $wearDn" -ForegroundColor Green }
  $assets += (Resolve-Path $WearApkPath).Path
}

# 3. Notes -------------------------------------------------------------------
$fileLines = @()
$installLines = @()
$shaLines = @()
foreach ($asset in $assets) {
  $item = Get-Item $asset
  $sha = (Get-FileHash $asset -Algorithm SHA256).Hash
  $size = '{0:N0}' -f $item.Length
  $shaLines += "- ``$($item.Name)``: ``$sha``"
  if ($item.Name -match 'wear.*\.apk$') {
    $fileLines += "- ``$($item.Name)``: Wear OS 컴패니언 릴리스 APK (``$size`` bytes)"
    $installLines += "- **Wear OS**: 워치 개발자 옵션 → 무선 디버깅 활성화 후 ``adb connect <워치_IP>:<포트> && adb install $($item.Name)``로 설치합니다."
  } elseif ($item.Extension -eq '.apk') {
    $fileLines += "- ``$($item.Name)``: Android용 릴리스 APK (``$size`` bytes)"
    $installLines += "- **Android**: ``$($item.Name)``를 다운로드해 설치합니다. v0.1.1 이후 버전을 설치했다면 그대로 업데이트됩니다. v0.1(디버그 서명)을 설치했다면 기존 앱을 삭제한 뒤 설치해 주세요. Play 프로텍트 경고가 뜨면 ""세부정보 더보기 → 무시하고 설치""를 선택합니다."
  } elseif ($item.Extension -eq '.exe') {
    $fileLines += "- ``$($item.Name)``: Windows 10/11 (x64) 설치 프로그램 (``$size`` bytes)"
    $installLines += "- **Windows 설치 파일 (권장)**: ``$($item.Name)``을 실행하면 시작 메뉴/바탕화면 바로가기와 **Windows 시작 시 백그라운드(트레이) 자동 실행**이 한 번에 설정됩니다. SmartScreen 경고가 뜨면 ""추가 정보 → 실행""을 선택합니다."
  } else {
    $fileLines += "- ``$($item.Name)``: Windows 10/11 (x64) 포터블 릴리스 (``$size`` bytes)"
    $installLines += "- **Windows 포터블 (무설치)**: ``$($item.Name)``의 압축을 **전체 해제**한 뒤 폴더 안의 ``tday.exe``를 실행합니다. (``flutter_windows.dll``과 ``data/`` 폴더가 같은 위치에 있어야 합니다.)"
  }
}

$changelogSection = ''
if ($ChangelogFile -and (Test-Path $ChangelogFile)) {
  $changelogBody = ([IO.File]::ReadAllText((Resolve-Path $ChangelogFile))).Trim()
  if ($changelogBody) {
    $changelogSection = "`n## 새로운 기능`n$changelogBody`n"
  }
}

$notes = @"
# Tday $Tag
$changelogSection
## 포함 파일
$($fileLines -join "`n")

## 설치 안내
$($installLines -join "`n")

## SHA-256 체크섬
$($shaLines -join "`n")
"@
$notesPath = Join-Path $outDir "notes-$Tag.md"
[IO.File]::WriteAllText((Join-Path $repoRoot $notesPath), $notes, (New-Object Text.UTF8Encoding($false)))

if ($DryRun) {
  Write-Host "DRY RUN: would create release $Tag with:" -ForegroundColor Cyan
  $assets | ForEach-Object { Write-Host "  $_ ($((Get-Item $_).Length) bytes)" }
  Write-Host "Notes: $notesPath"
  exit 0
}

# 4. Publish -----------------------------------------------------------------
gh release create $Tag @assets --target $commit --title "Tday $Tag" --notes-file $notesPath --latest
if ($LASTEXITCODE -ne 0) { Stop-Release 'gh release create failed.' }

$repo = gh repo view --json nameWithOwner --jq '.nameWithOwner'
Write-Host ''
Write-Host "Released: https://github.com/$repo/releases/tag/$Tag" -ForegroundColor Green
foreach ($asset in $assets) {
  Write-Host "Download: https://github.com/$repo/releases/download/$Tag/$(Split-Path -Leaf $asset)" -ForegroundColor Green
}
