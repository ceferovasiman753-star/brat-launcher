import re
from pathlib import Path

for gradle_file in [Path("android/app/build.gradle"), Path("android/app/build.gradle.kts")]:
    if gradle_file.exists():
        txt = gradle_file.read_text(encoding="utf-8")
        if "namespace" not in txt:
            txt = re.sub(
                r'(android\s*\{)',
                r'\1\n    namespace = "com.asiman.runner"',
                txt,
                count=1,
            )
        txt = re.sub(r'compileSdk\s*=\s*flutter\.compileSdkVersion', 'compileSdk = 34', txt)
        txt = re.sub(r'compileSdk\s+flutter\.compileSdkVersion', 'compileSdk 34', txt)
        txt = re.sub(r'targetSdk\s*=\s*flutter\.targetSdkVersion', 'targetSdk = 34', txt)
        txt = re.sub(r'targetSdk\s+flutter\.targetSdkVersion', 'targetSdk 34', txt)
        txt = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 24', txt)
        txt = re.sub(r'minSdk\s+flutter\.minSdkVersion', 'minSdk 24', txt)
        txt = re.sub(r'jvmTarget\s*=\s*JavaVersion\.VERSION_1_8\.toString\(\)', "jvmTarget = '17'", txt)
        txt = re.sub(r'jvmTarget\s*=\s*"1\.8"', "jvmTarget = '17'", txt)
        gradle_file.write_text(txt, encoding="utf-8")

kt_src = Path("native_bridge/MainActivity.kt")
if kt_src.exists():
    for base in [Path("android/app/src/main/kotlin/com/asiman/runner"), Path("android/app/src/main/java/com/asiman/runner")]:
        base.mkdir(parents=True, exist_ok=True)
        (base / "MainActivity.kt").write_text(kt_src.read_text(encoding="utf-8"), encoding="utf-8")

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
