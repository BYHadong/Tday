param(
  [string]$OutDir = "D:\project\tday\.shots"
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path $OutDir)) {
  New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
}

Write-Host "Capturing Tday site screenshots into $OutDir ..."
flutter test integration_test/site_screenshots_test.dart -d windows `
  --dart-define=TDAY_PROFILE=shots `
  --dart-define="SHOT_DIR=$OutDir"

if ($LASTEXITCODE -ne 0) {
  exit $LASTEXITCODE
}

Get-ChildItem -Path $OutDir -Filter *.png | Sort-Object Name | Format-Table Name, Length
