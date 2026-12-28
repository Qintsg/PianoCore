#!/usr/bin/env bash
# 项目：小米平板8 Pro双系统维护
# 文件：build-android.sh
# 作者：Codex
# 日期：2026-12-27
# 制作SukiSU Nova只读检测包。只收录检测脚本和模块说明。

set -euo pipefail
umask 077
[[ $EUID != 0 ]] || exit 1
base=$(cd "$(dirname "$0")" && pwd -P)
name=Piano-Sleep-Check-v1.1.zip
mkdir -p "$base/private"
work=$(mktemp -d "$base/private/check.XXXXXXXX")
trap 'cd "$base" && rm -r -- "$work"' EXIT
mkdir "$work/package"
cd "$work/package"
install -m 0644 "$base/android/module.prop" .
install -m 0755 "$base/android"/{customize,action,offline}.sh .
install -m 0644 "$base/../resize-192/module/checks.sh" .
touch skip_mount
zip -Xq "$work/$name" module.prop skip_mount customize.sh action.sh offline.sh checks.sh
busybox unzip -q "$work/$name" -d "$work/unpacked"
diff -qr . "$work/unpacked"
cd "$work/unpacked"
for script in customize.sh action.sh offline.sh; do
    busybox ash -n "$script"
    result=0
    busybox ash "$script" || result=$?
    [[ $result == 1 ]]
done
mv "$work/$name" "$base/private/$name"
echo "已生成 $name，三个入口均在Ubuntu上拒绝运行。"
