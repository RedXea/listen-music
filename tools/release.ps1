# Локальная сборка релиза: APK + Windows ZIP, SHA-256 и latest.json.
#
#   powershell -ExecutionPolicy Bypass -File tools/release.ps1
#   powershell -ExecutionPolicy Bypass -File tools/release.ps1 -SkipWindows
#   powershell -ExecutionPolicy Bypass -File tools/release.ps1 -SkipTests -Notes "Коротко о релизе"
#
# Результат — папка dist/:
#   ListenMusic-v<версия>.apk
#   ListenMusic-v<версия>-windows.zip
#   SHA256SUMS.txt
#   latest.json            (манифест для будущего автообновления)
#
# Требуется android/key.properties с release-ключом (см. docs/RELEASING.md).
# Без него APK соберётся с debug-подписью — для публикации это не годится.

param(
  [switch]$SkipWindows,
  [switch]$SkipTests,
  [string]$Notes = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Write-Step([string]$text) {
  Write-Host ""
  Write-Host "== $text" -ForegroundColor Green
}

function Invoke-Checked([string]$label, [scriptblock]$action) {
  & $action
  if ($LASTEXITCODE -ne 0) { throw "$label завершилось с кодом $LASTEXITCODE" }
}

# ------------------------------------------------------------------ Версия

$pubspec = Get-Content pubspec.yaml -Raw
if ($pubspec -notmatch '(?m)^version:\s*([0-9.]+)\+(\d+)') {
  throw 'Не удалось прочитать version из pubspec.yaml (ожидается X.Y.Z+N)'
}
$version = $Matches[1]
$build = [int]$Matches[2]
Write-Host "Версия $version, build $build" -ForegroundColor Cyan

# ------------------------------------------------------------------ Проверки

if (-not $SkipTests) {
  Write-Step 'flutter analyze'
  Invoke-Checked 'flutter analyze' { flutter analyze }

  Write-Step 'flutter test'
  Invoke-Checked 'flutter test' { flutter test }
}

if (-not (Test-Path 'android\key.properties')) {
  Write-Warning 'android/key.properties не найден: APK будет подписан debug-ключом.'
} else {
  Write-Host 'Подпись: release-ключ из android/key.properties' -ForegroundColor Cyan
}

# ------------------------------------------------------------------ Android

Write-Step 'flutter build apk --release'
Invoke-Checked 'Сборка APK' { flutter build apk --release }

$apk = 'build\app\outputs\flutter-apk\app-release.apk'
if (-not (Test-Path $apk)) { throw "Не найден APK: $apk" }

$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force -Path $dist | Out-Null

$apkOut = Join-Path $dist "ListenMusic-v$version.apk"
Copy-Item -Force $apk $apkOut
Write-Host "APK -> $apkOut" -ForegroundColor Cyan

# ------------------------------------------------------------------ Windows

$zipOut = $null
if (-not $SkipWindows) {
  # Windows-сборка падает, если приложение запущено: exe и DLL заблокированы.
  $running = Get-Process | Where-Object { $_.ProcessName -in @('Listen Music', 'listen_music', 'yandex_music_player') }
  if ($running) {
    Write-Step 'Останавливаю запущенное приложение'
    $running | Stop-Process -Force
    Start-Sleep -Milliseconds 700
  }

  Write-Step 'flutter build windows --release'
  Invoke-Checked 'Сборка Windows' { flutter build windows --release }

  $release = 'build\windows\x64\runner\Release'
  if (-not (Test-Path $release)) { throw "Не найдена папка сборки: $release" }

  $zipOut = Join-Path $dist "ListenMusic-v$version-windows.zip"
  if (Test-Path $zipOut) { Remove-Item -Force $zipOut }

  # В релиз идёт только «Listen Music.exe»; служебная копия с именем
  # CMake-цели нужна для flutter run и в архив не попадает.
  $serviceExe = Join-Path $release 'listen_music.exe'
  if (Test-Path $serviceExe) { Remove-Item -Force $serviceExe }
  Compress-Archive -Path (Join-Path $release '*') -DestinationPath $zipOut -CompressionLevel Optimal
  Write-Host "ZIP -> $zipOut" -ForegroundColor Cyan
}

# ------------------------------------------------------------------ Метаданные

function Get-Sha256([string]$path) {
  (Get-FileHash -Path $path -Algorithm SHA256).Hash.ToLowerInvariant()
}

$apkHash = Get-Sha256 $apkOut
$zipHash = if ($zipOut) { Get-Sha256 $zipOut } else { $null }

$sums = @("$apkHash  $(Split-Path -Leaf $apkOut)")
if ($zipOut) { $sums += "$zipHash  $(Split-Path -Leaf $zipOut)" }
Set-Content -Path (Join-Path $dist 'SHA256SUMS.txt') -Value ($sums -join "`n") -Encoding ascii

$manifest = [ordered]@{
  version    = $version
  build      = $build
  released   = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  notes      = $Notes
  android    = [ordered]@{
    file   = Split-Path -Leaf $apkOut
    size   = (Get-Item $apkOut).Length
    sha256 = $apkHash
  }
  windows    = if ($zipOut) {
    [ordered]@{
      file   = Split-Path -Leaf $zipOut
      size   = (Get-Item $zipOut).Length
      sha256 = $zipHash
    }
  } else { $null }
}
$manifest | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $dist 'latest.json') -Encoding UTF8

Write-Step 'Готово'
Get-ChildItem $dist | ForEach-Object {
  '{0}  {1:N1} МБ' -f $_.Name, ($_.Length / 1MB)
}

Write-Host ''
Write-Host "Проверьте файлы и отправьте тег:" -ForegroundColor Yellow
Write-Host "  git add -A; git commit -m `"release v$version`""
Write-Host "  git tag v$version"
Write-Host "  git push origin main --tags"
Write-Host ''
Write-Host 'Windows ZIP при необходимости прикрепите к релизу вручную.' -ForegroundColor Yellow
