#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 build.sh
# 作者 Codex
# 日期 2026-12-29
# 使用本机ARM64 Android构建工具制作电源菜单APK，签名材料仅从环境指定的本机路径读取。
set -euo pipefail
umask 077
cd "$(dirname "$0")"
: "${ANDROID_JAR:?}" "${ANDROID_BUILD_TOOLS:?}" "${XPOSED_API:?}" "${PIANO_APK_KEY:?}" "${PIANO_APK_CERT:?}"
tools=$ANDROID_BUILD_TOOLS
src=src/io/github/qintsg/pianopower
out=../../private/PianoPower-1.0.1.apk
mkdir -p ../../private
work=$(mktemp -d)
trap 'rm -r -- "$work"' EXIT
mkdir "$work"/{classes,tests}
javac --release 8 -encoding UTF-8 -d "$work/tests" "$src/Swipe.java" tests/SwipeTest.java
java -ea -cp "$work/tests" io.github.qintsg.pianopower.SwipeTest
javac --release 8 -encoding UTF-8 -classpath "$ANDROID_JAR:$XPOSED_API" -d "$work/classes" "$src"/*.java
java -jar "$tools/lib/dx.jar" --dex --min-sdk-version=34 --output="$work/classes.dex" "$work/classes"
"$tools/aapt" package -M AndroidManifest.xml -I "$ANDROID_JAR" -A assets -S res -F "$work/menu.apk"
(cd "$work" && "$tools/aapt" add menu.apk classes.dex)
"$tools/zipalign" 4 "$work/menu.apk" "$work/aligned.apk"
java -jar "$tools/apksigner.jar" sign --key "$PIANO_APK_KEY" --cert "$PIANO_APK_CERT" \
    --out "$work/signed.apk" "$work/aligned.apk"
java -jar "$tools/apksigner.jar" verify --verbose "$work/signed.apk"
"$tools/zipalign" -c 4 "$work/signed.apk"
unzip -p "$work/signed.apk" assets/xposed_init | cmp - assets/xposed_init
install -m 0600 "$work/signed.apk" "$out"
echo "$out"
