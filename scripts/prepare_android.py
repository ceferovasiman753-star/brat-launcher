from pathlib import Path

build_gradle = Path("android/app/build.gradle")
if build_gradle.exists():
    txt = build_gradle.read_text(encoding="utf-8")
    txt = txt.replace("compileSdk = flutter.compileSdkVersion", "compileSdk = 34")
    txt = txt.replace("compileSdk flutter.compileSdkVersion", "compileSdk 34")
    txt = txt.replace("targetSdk = flutter.targetSdkVersion", "targetSdk = 34")
    txt = txt.replace("targetSdk flutter.targetSdkVersion", "targetSdk 34")
    txt = txt.replace("minSdk = flutter.minSdkVersion", "minSdk = 24")
    txt = txt.replace("minSdk flutter.minSdkVersion", "minSdk 24")
    txt = txt.replace("jvmTarget = JavaVersion.VERSION_1_8.toString()", "jvmTarget = '17'")
    txt = txt.replace('jvmTarget = "1.8"', "jvmTarget = '17'")
    build_gradle.write_text(txt, encoding="utf-8")

kt_dir = Path("android/app/src/main/kotlin/com/asiman/runner")
kt_src = Path("native_bridge/MainActivity.kt")
if kt_dir.exists() and kt_src.exists():
    (kt_dir / "MainActivity.kt").write_text(kt_src.read_text(encoding="utf-8"), encoding="utf-8")

manifest = Path("android/app/src/main/AndroidManifest.xml")
if manifest.exists():
    mtxt = manifest.read_text(encoding="utf-8")
    perms = [
        '<uses-permission android:name="android.permission.INTERNET"/>',
        '<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>',
        '<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"/>',
    ]
    for p in perms:
        if p not in mtxt and "<application" in mtxt:
            mtxt = mtxt.replace("<application", "    " + p + "\n    <application", 1)
    manifest.write_text(mtxt, encoding="utf-8")
