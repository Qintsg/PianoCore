#!/usr/bin/env bash
# 项目：PianoSwitch
# 文件：package.sh
# 作者：Codex
# 日期：2026-12-28
# 构建SukiSU Nova检查模块，导入和点击执行均不写启动目标。
set -euo pipefail
umask 077
cd "$(dirname "$0")"
mkdir -p private
temp=$(mktemp -d "$PWD/private/package.XXXXXXXX")
trap 'rm -r -- "$temp"' EXIT
install -m 0755 android-check.sh "$temp/action.sh"
install -m 0644 module.prop LICENSE "$temp/"
touch "$temp/skip_mount"
(cd "$temp" && zip -Xq check.zip action.sh module.prop LICENSE skip_mount)
mv "$temp/check.zip" private/PianoSwitch-Check.zip
