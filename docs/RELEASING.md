# Как выпускать релизы

## Один раз: ключ подписи

APK для Android должен быть подписан одним и тем же ключом. Иначе новая версия
не установится поверх старой.

```powershell
keytool -genkeypair -v `
  -keystore "$HOME\keys\listenmusic-release.jks" `
  -alias listenmusic -keyalg RSA -keysize 4096 -validity 10000 `
  -dname "CN=Listen Music, O=mellroot, C=RU"
```

Создайте `android/key.properties` (файл в `.gitignore`):

```properties
storePassword=ПАРОЛЬ
keyPassword=ПАРОЛЬ
keyAlias=listenmusic
storeFile=D:/keys/listenmusic-release.jks
```

Для CI положите тот же ключ в секреты репозитория
(**Settings → Secrets and variables → Actions**):

| Секрет | Значение |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | `.jks`, закодированный в base64 |
| `ANDROID_KEYSTORE_PASSWORD` | пароль хранилища |
| `ANDROID_KEY_PASSWORD` | пароль ключа |
| `ANDROID_KEY_ALIAS` | `listenmusic` |

Base64 для Windows:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("D:\keys\listenmusic-release.jks")) | Set-Clipboard
```

> Храните `.jks` и пароли в менеджере секретов. Потеря ключа означает, что
> обновление придётся ставить после удаления приложения.

## Номер версии

В `pubspec.yaml`:

```yaml
version: 1.2.0+3
#        ^     ^
#        |     versionCode — всегда увеличивается
#        versionName — то, что видит пользователь
```

Перед каждым релизом увеличивайте **build number** (`+N`). Android не установит
обновление с меньшим или равным кодом версии.

## Локальная проверка и сборка

```powershell
flutter pub get
flutter analyze
flutter test

powershell -ExecutionPolicy Bypass -File tools/release.ps1
```

Скрипт собирает APK и Windows ZIP в `dist/`, считает SHA-256 и пишет
`dist/latest.json`. Флаг `-SkipWindows` собирает только Android,
`-SkipTests` пропускает анализатор и тесты.

## Публикация

```powershell
git tag v1.2.0
git push origin main
git push origin v1.2.0
```

Тег `v*` запускает workflow **Android Release**: он проверяет код, собирает
подписанный APK и создаёт GitHub Release с файлом и `SHA256SUMS.txt`.

Windows-сборка запускается вручную: **Actions → Windows Build → Run workflow**.
Готовый ZIP скачивается из артефактов и прикрепляется к релизу.

## Проверка после публикации

1. Скачайте APK из релиза на чистое устройство или эмулятор.
2. Установите поверх предыдущей версии — настройки и вход должны сохраниться.
3. Проверьте `sha256sum ListenMusic-vX.Y.Z.apk` (Windows:
   `Get-FileHash .\ListenMusic.apk -Algorithm SHA256`).
