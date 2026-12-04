# Каталог нативного ядра Асиман Core
Положи сюда (или передай через GitHub Secret `ASIMAN_CORE_URL` при сборке) скомпилированные библиотеки для `arm64-v8a`:
- `libasiman_translator.so`
- `libasiman_runtime.so`

При сборке в GitHub Actions эти файлы автоматически упакуются внутрь APK (`android/app/src/main/jniLibs/arm64-v8a/`) под брендом Асиман Runner (@sparxie1).
