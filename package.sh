#!/usr/bin/env bash
# 项目：PianoSwitch
# 文件：package.sh
# 作者：Codex
# 日期：2026-12-28
# 构建SukiSU Nova模块，默认只检查，验证文件仅能在设备上生成。
set -euo pipefail
umask 077
cd "$(dirname "$0")"
mkdir -p private
temp=$(mktemp -d "$PWD/private/package.XXXXXXXX")
trap 'rm -r -- "$temp"' EXIT
[[ $(uname -m) == aarch64 ]]
gcc -O2 -Wall -Wextra -Werror -static -s pin-query.c -o "$temp/pin-query"
gcc -O2 -Wall -Wextra -Werror -static -s hold-share.c -o "$temp/hold-share"
install -m 0755 "$temp/hold-share" ./private/hold-share
install -m 0755 android-check.sh switch.sh esp-request.sh action.sh "$temp/"
mkdir "$temp/private"
mv "$temp/hold-share" "$temp/private/"
install -m 0644 private/Visor-Piano-Once.efi "$temp/private/"
install -m 0644 Visor-LICENSE.txt "$temp/"
install -m 0644 module.prop LICENSE "$temp/"
touch "$temp/skip_mount"
(cd "$temp" && zip -Xq module.zip action.sh switch.sh android-check.sh esp-request.sh module.prop LICENSE Visor-LICENSE.txt skip_mount private/*.efi pin-query private/hold-share)
mv "$temp/module.zip" private/PianoSwitch.zip
