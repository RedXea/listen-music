# Сборка обеих платформ и подготовка файлов для лендинга.
#
#   powershell -ExecutionPolicy Bypass -File tools/package.ps1
#   powershell -ExecutionPolicy Bypass -File tools/package.ps1 -SkipApk
#   powershell -ExecutionPolicy Bypass -File tools/package.ps1 -SkipWindows
#
# Результат:
#   site/public/downloads/ListenMusic.apk
#   site/public/downloads/ListenMusic-windows.zip
#
# Лендинг (server/download_server.dart) отдаёт эти файлы по
# /download/android и /download/windows и считает скачивания.

param(
  [switch]$SkipApk,
  [switch]$SkipWindows,
  [switch]$KeepAppRunning
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$downloads = Join-Path $root 'site\public\downloads'
New-Item -ItemType Directory -Force -Path $downloads | Out-Null

function Write-Step([string]$text) {
  Write-Host ""
  Write-Host "== $text" -ForegroundColor Green
}

# Windows-сборка падает, если приложение уже запущено: exe и DLL заблокированы.
if (-not $SkipWindows) {
  $running = Get-Process | Where-Object { $_.ProcessName -in @('Listen Music', 'listen_music', 'yandex_music_player') }
  if ($running -and -not $KeepAppRunning) {
    Write-Step "Останавливаю запущенное приложение"
    $running | Stop-Process -Force
    Start-Sleep -Milliseconds 600
  }
}

# ------------------------------------------------------------------ Android

if (-not $SkipApk) {
  Write-Step "flutter build apk --release"
  & flutter build apk --release
  if ($LASTEXITCODE -ne 0) { throw "Сборка APK завершилась с кодом $LASTEXITCODE" }

  $apk = Join-Path $root 'build\app\outputs\flutter-apk\app-release.apk'
  if (-not (Test-Path $apk)) { throw "Не найден APK: $apk" }

  $target = Join-Path $downloads 'ListenMusic.apk'
  Copy-Item -Force $apk $target
  $sizeMb = [math]::Round((Get-Item $target).Length / 1MB, 1)
  Write-Host "APK -> $target ($sizeMb МБ)" -ForegroundColor Cyan
}

# ------------------------------------------------------------------ Windows

if (-not $SkipWindows) {
  Write-Step "flutter build windows --release"
  & flutter build windows --release
  if ($LASTEXITCODE -ne 0) { throw "Сборка Windows завершилась с кодом $LASTEXITCODE" }

  $release = Join-Path $root 'build\windows\x64\runner\Release'
  if (-not (Test-Path $release)) { throw "Не найдена папка сборки: $release" }

  $zip = Join-Path $downloads 'ListenMusic-windows.zip'
  if (Test-Path $zip) { Remove-Item -Force $zip }

  # В релиз идёт только «Listen Music.exe»; служебная копия с именем
  # CMake-цели нужна для flutter run и в архив не попадает.
  $serviceExe = Join-Path $release 'listen_music.exe'
  if (Test-Path $serviceExe) { Remove-Item -Force $serviceExe }

  Write-Step "Упаковываю Windows-сборку в ZIP"
  # Compress-Archive кладёт файлы в корень архива, поэтому распакованный
  # Listen Music.exe лежит рядом с data\ и DLL.
  Compress-Archive -Path (Join-Path $release '*') -DestinationPath $zip -CompressionLevel Optimal
  $sizeMb = [math]::Round((Get-Item $zip).Length / 1MB, 1)
  Write-Host "ZIP -> $zip ($sizeMb МБ)" -ForegroundColor Cyan
}

Write-Step "Готово"
Get-ChildItem $downloads | ForEach-Object {
  "{0}  {1:N1} МБ" -f $_.Name, ($_.Length / 1MB)
}
Write-Host ""
Write-Host "Запуск лендинга: dart run server/download_server.dart" -ForegroundColor Yellow
