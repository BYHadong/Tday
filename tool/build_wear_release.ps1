$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$androidDir = Join-Path $repoRoot 'android'
$releaseOutDir = Join-Path $repoRoot 'build\release'
New-Item -ItemType Directory -Force -Path $releaseOutDir | Out-Null

if (-not $env:JAVA_HOME) {
    $jdkLine = (flutter config --list | Select-String 'jdk-dir:' | Select-Object -First 1).ToString()
    if ($jdkLine -match 'jdk-dir:\s*(.+)$') {
        $env:JAVA_HOME = $Matches[1].Trim()
    }
}
Write-Host "Using JAVA_HOME=$env:JAVA_HOME"

Push-Location $androidDir
try {
    & .\gradlew.bat :wear:testDebugUnitTest :wear:assembleDebug :wear:assembleRelease :wear:bundleRelease --no-daemon
    if ($LASTEXITCODE -ne 0) {
        throw "Gradle build failed with exit code $LASTEXITCODE"
    }
} finally {
    Pop-Location
}

$apkSrc = Join-Path $repoRoot 'build\wear\outputs\apk\release\wear-release.apk'
$aabSrc = Join-Path $repoRoot 'build\wear\outputs\bundle\release\wear-release.aab'
$apkDst = Join-Path $releaseOutDir 'Tday-wear-v0.1.0.apk'
$aabDst = Join-Path $releaseOutDir 'Tday-wear-v0.1.0.aab'

Copy-Item $apkSrc $apkDst -Force
Copy-Item $aabSrc $aabDst -Force

$localProps = Get-Content (Join-Path $androidDir 'local.properties') | Where-Object { $_ -match '^sdk\.dir=' } | Select-Object -First 1
$sdkDir = ($localProps -replace '^sdk\.dir=', '').Replace('\\', '\').Replace('\:', ':')
$latestBuildTools = Get-ChildItem (Join-Path $sdkDir 'build-tools') | Sort-Object Name -Descending | Select-Object -First 1
$apksigner = Join-Path $latestBuildTools.FullName 'apksigner.bat'

Write-Host "`nVerifying APK signature with $apksigner..."
& $apksigner verify --print-certs $apkDst
if ($LASTEXITCODE -ne 0) {
    throw "apksigner verification failed!"
}

Write-Host "`nSHA-256 Checksums:"
Get-FileHash $apkDst, $aabDst -Algorithm SHA256 | Format-Table Algorithm, Hash, Path -AutoSize
