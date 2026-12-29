#!/usr/bin/env bash
# 项目：PianoSwitch
# 文件：package.sh
# 作者：Codex
# 日期：2026-12-28
# 构建SukiSU Nova模块，默认只检查，验证文件仅能在设备上生成。
set -euo pipefail
umask 077
[[ $# == 0 || ( $# == 1 && $1 == --report-only ) ]] || exit 2
cd "$(dirname "$0")/.."
mkdir -p private
temp=$(mktemp -d "$PWD/private/package.XXXXXXXX")
trap 'rm -r -- "$temp"' EXIT
[[ $(uname -m) == aarch64 ]]
gcc -O2 -Wall -Wextra -Werror -static -s android/native/pin-query.c -o "$temp/pin-query"
install -m 0755 android/module/android-check.sh "$temp/"
install -m 0644 LICENSE "$temp/"
touch "$temp/skip_mount"
install -m 0644 android/module/diagnose-install.sh "$temp/customize.sh"
gcc -O2 -Wall -Wextra -Werror -static -s android/native/storage-report.c -o "$temp/storage-report"
install -m 0755 android/module/diagnose.sh android/module/ufs-report.sh "$temp/"
cat > "$temp/module.prop" <<'EOF'
id=piano_switch_report
name=PianoSwitch Report
version=1.4
versionCode=5
author=Qintsg
description=导入时保存本机休眠条件报告，无开机任务。
EOF
(cd "$temp" && zip -Xq report.zip customize.sh diagnose.sh ufs-report.sh android-check.sh module.prop LICENSE skip_mount pin-query storage-report)
mv "$temp/report.zip" private/PianoSwitch-Report-1.4.zip
if [[ $# == 1 ]]; then exit 0; fi

gcc -O2 -Wall -Wextra -Werror -static -s src/hold-share.c -o "$temp/hold-share"
install -m 0755 "$temp/hold-share" ./private/hold-share
install -m 0755 runtime/switch.sh runtime/esp-request.sh android/module/action.sh "$temp/"
mkdir "$temp/private"
mv "$temp/hold-share" "$temp/private/"
install -m 0644 private/Visor-Piano-Once.efi "$temp/private/"
install -m 0644 uefi/Visor-LICENSE.txt android/module/module.prop "$temp/"
(cd "$temp" && zip -Xq module.zip action.sh switch.sh android-check.sh esp-request.sh module.prop LICENSE Visor-LICENSE.txt skip_mount private/*.efi pin-query private/hold-share)
mv "$temp/module.zip" private/PianoSwitch.zip
gcc -O2 -Wall -Wextra -Werror -static -s android/native/reserve-android.c -o "$temp/reserve-android"
install -m 0644 android/module/reserve-install.sh "$temp/customize.sh"
install -m 0755 android/module/reserve-run.sh "$temp/"
cat > "$temp/module.prop" <<'EOF'
id=piano_switch_space
name=PianoSwitch Space 16GiB
version=1.2
versionCode=3
author=Qintsg
description=导入即预留16GiB，重复导入只检查，卸载模块保留文件。无开机任务。
EOF
(cd "$temp" && zip -Xq space.zip customize.sh reserve-run.sh reserve-android module.prop LICENSE skip_mount)
mv "$temp/space.zip" private/PianoSwitch-Space-16GiB-v1.2.zip
