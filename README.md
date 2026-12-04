# БратЛаунчер

Лаунчер-каталог программ с сохранением в блокнот, разделением по мощности устройства (бюджетник / флагман) и вкладкой «Окно».

## Как закинуть на GitHub через Termux

```bash
unzip brat_launcher.zip
cd brat_launcher
git init
git add .
git commit -m "Initial commit"
git branch -M main
git remote add origin https://github.com/USERNAME/REPO_NAME.git
git push -u origin main
```

## Как скачать готовый APK

После `git push` зайди в свой репозиторий на GitHub → вкладка **Actions** → выбери последний запуск **Build Android APK** → внизу в разделе **Artifacts** скачай `brat-launcher-apk` (внутри лежит `app-release.apk`).
