#!/usr/bin/env bash
# 本地构建：版本名跟随 CHANGELOG，每次构建分配新的内部版本号。
set -euo pipefail

# 脚本在 lib/scripts/ 下，项目根是上两级
cd "$(dirname "$0")/../.."

ABI="${1:-arm64}"
VERSION_JSON=$(dart tool/build_version.dart)
NAME=$(printf '%s' "$VERSION_JSON" | sed -n 's/.*"pili.name":"\([^"]*\)".*/\1/p')
CODE=$(printf '%s' "$VERSION_JSON" | sed -n 's/.*"pili.code":\([0-9]*\).*/\1/p')
if [ -z "$NAME" ] || [ -z "$CODE" ]; then
  echo 'Failed to reserve build version' >&2
  exit 1
fi

echo ">> versionName=$NAME versionCode=$CODE"
BUILD_ARGS=(--release --build-name="$NAME" --build-number="$CODE" --dart-define-from-file=pili_release.json --pub)
if [ "$ABI" != 'universal' ]; then
  BUILD_ARGS+=(--target-platform "android-$ABI")
fi

PUB_HOSTED_URL=https://pub.flutter-io.cn \
FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn \
flutter build apk "${BUILD_ARGS[@]}"

OUT="build/app/outputs/flutter-apk/app-release.apk"
DEST="build/app/outputs/flutter-apk/Pilione-$NAME+$CODE-release-$ABI.apk"
cp "$OUT" "$DEST"

echo ">> APK: $DEST"
echo "   versionName=$NAME versionCode=$CODE"
sha256sum "$DEST" > "$DEST.sha256"
