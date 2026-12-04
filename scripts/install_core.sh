#!/usr/bin/env bash
set -e
mkdir -p android/app/src/main/jniLibs/arm64-v8a
if [ -n "$CORE_BUNDLE_URL" ]; then
  curl -fL "$CORE_BUNDLE_URL" -o core_bundle.zip
  unzip -o core_bundle.zip -d android/app/src/main/jniLibs/arm64-v8a/
elif ls engine_bundle/*.so >/dev/null 2>&1; then
  cp engine_bundle/*.so android/app/src/main/jniLibs/arm64-v8a/
fi
