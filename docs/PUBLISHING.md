# Первая публикация на GitHub

## 1. Создать репозиторий

Откройте <https://github.com/new> и создайте **пустой публичный** репозиторий
(например, `listen-music`). Не добавляйте README, лицензию и `.gitignore` —
они уже есть в проекте.

## 2. Отправить код

```powershell
git remote add origin https://github.com/ВАШ_ЛОГИН/listen-music.git
git push -u origin main
```

При первом пуше Git Credential Manager откроет браузер для входа в GitHub.

## 3. Добавить секреты подписи

Без них CI не соберёт подписанный APK. Секреты добавляются в
**Settings → Secrets and variables → Actions → New repository secret**.

`ANDROID_KEYSTORE_BASE64` — скопируйте в буфер:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("D:\Music\keys\listenmusic-release.jks")) | Set-Clipboard
```

Остальные значения возьмите из `D:\Music\keys\keystore-info.txt`:

| Секрет | Значение |
|---|---|
| `ANDROID_KEYSTORE_PASSWORD` | пароль хранилища |
| `ANDROID_KEY_PASSWORD` | пароль ключа |
| `ANDROID_KEY_ALIAS` | `listenmusic` |

## 4. Первый релиз

Вариант A — автоматически:

```powershell
git tag v1.2.0
git push origin v1.2.0
```

Через пару минут появится **Releases → v1.2.0** с APK и `SHA256SUMS.txt`.
Windows ZIP можно прикрепить туда же: соберите его через
**Actions → Windows Build → Run workflow** и загрузите артефакт в релиз.

Вариант B — вручную, без CI: создайте релиз на GitHub и прикрепите файлы из
`dist/` (`ListenMusic-v1.2.0.apk`, `ListenMusic-v1.2.0-windows.zip`,
`SHA256SUMS.txt`).

## 5. Оформление репозитория

- **Description**: `Неофициальный клиент Яндекс Музыки для Android и Windows`
- **Topics**: `flutter`, `dart`, `android`, `windows`, `music`, `yandex-music`
- В настройках репозитория включите **Releases** и, при желании, **Discussions**.

## 6. Что важно помнить

- Репозиторий публичный, а приложение использует неофициальный API Яндекс
  Музыки. Это может привести к претензиям правообладателей или Яндекса и
  удалению репозитория по DMCA. Не добавляйте в релизы аудиофайлы.
- `android/key.properties`, `*.jks`, `*.keystore` и `dist/` уже в `.gitignore`.
  Не коммитьте их.
- Перед каждым релизом увеличивайте build number в `pubspec.yaml` и не меняйте
  ключ подписи.
