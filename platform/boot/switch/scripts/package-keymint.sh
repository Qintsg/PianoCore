#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 package-keymint.sh
# 作者 Codex
# 日期 2026-12-30
# 使用NDK r27d的ARM64开发文件和VNDK 34的系统Binder链接接口构建检查包。
set -euo pipefail
umask 077
export LC_ALL=C
: "${ANDROID_NDK_ROOT:?}" "${PIANO_BINDER_SDK:?}"
pre=$(realpath -e "$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64")
sdk=$(realpath -e "$PIANO_BINDER_SDK")
[[ -s $sdk/android/binder_manager.h && -s $sdk/libbinder_ndk.so ]]
cd "$(dirname "$0")/.."
mkdir -p private
out=private/PianoSwitch-KeyMint-1.0.zip
stage=$(mktemp -d "$PWD/private/keymint.XXXXXXXX")
trap 'rm -r -- "$stage"' EXIT

clang --target=aarch64-linux-android34 --sysroot="$pre/sysroot" -fuse-ld=lld --rtlib=compiler-rt \
    -resource-dir="$pre/lib/clang/18" -isystem "$(clang -print-resource-dir)/include" \
    -I"$sdk" -std=c++17 -Os -Wall -Wextra -Werror -fPIE -pie \
    -Wl,-z,relro,-z,now,-z,max-page-size=16384 -o "$stage/keymint-report" \
    android/native/keymint-report.cpp "$sdk/libbinder_ndk.so"

install -m 0644 android/module/keymint-install.sh "$stage/customize.sh"
install -m 0644 LICENSE "$stage/"
touch "$stage/skip_mount"
cat > "$stage/module.prop" <<'EOF'
id=piano_keymint_report
name=PianoSwitch KeyMint
version=1.0
versionCode=1
author=Qintsg
description=导入时检查KeyMint附加扩展，仅在安装日志显示结果。
EOF
(cd "$stage" && zip -Xq keymint.zip customize.sh module.prop keymint-report skip_mount LICENSE)
bash tests/test-keymint-report.sh "$stage/keymint.zip"
mv "$stage/keymint.zip" "$out"
echo "$out"
