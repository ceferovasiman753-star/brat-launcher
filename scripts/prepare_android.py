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
        txt = re.sub(r'jvmTarget\s*=\s*JavaVersion\.VERSION_1_8\.toString\(\)', "jvmTarget = '17'", txt)
        txt = re.sub(r'jvmTarget\s*=\s*"1\.8"', "jvmTarget = '17'", txt)
        gradle_file.write_text(txt, encoding="utf-8")

bridge_path = Path("native_bridge/MainActivity.kt")
if bridge_path.exists():
    bridge_body = bridge_path.read_text(encoding="utf-8")
    for kt_file in Path("android/app/src/main").rglob("MainActivity.kt"):
        orig = kt_file.read_text(encoding="utf-8")
        pkg_match = re.search(r'^\s*package\s+[\w.]+', orig, flags=re.MULTILINE)
        pkg_line = pkg_match.group(0) if pkg_match else "package com.asiman.runner"
        kt_file.write_text(pkg_line + "\n\n" + bridge_body, encoding="utf-8")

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
