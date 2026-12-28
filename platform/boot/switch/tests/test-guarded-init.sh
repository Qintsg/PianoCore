#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 test-guarded-init.sh
# 作者 Codex
# 日期 2026-12-28
# 对Android 17的init副本应用补丁，并在普通进程中核实拒绝路径没有访问电源或设备。
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 2 && -s $1/init/first_stage_init.cpp && -s $2/libdm/include/libdm/dm.h ]] || exit 2
base=$(cd "$(dirname "$0")/.." && pwd -P)
work=$(mktemp -d)
trap 'rm -r -- "$work"' EXIT
mkdir "$work/init"
cp "$1/init/first_stage_init.cpp" "$1/init/first_stage_mount_android.cpp" "$work/init/"
patch --batch --fuzz=0 -d "$work" -p1 < "$base/android/early/guarded-resume.patch"
cp "$base"/src/piano_{device,probe,resume}.h "$work/init/"
lib=/usr/lib/$(dpkg-architecture -qDEB_HOST_MULTIARCH)/android
"${CXX:-g++}" -O2 -Wall -Wextra -Werror -std=c++20 -I"$work/init" \
    -isystem "$1/init" -isystem "$2/libdm/include" \
    -isystem "${ANDROID_HEADERS:-/usr/include/android}" "$base/tests/guarded-init.cpp" \
    -L"$lib" -Wl,-rpath,"$lib" -l:libbase.so.0 -o "$work/guarded-init"
strace -qq -e trace=%file,write,getpid -o "$work/calls" "$work/guarded-init"
grep -Fq 'getpid(' "$work/calls"
if grep -Eq '/sys/power/|/dev/block/|/dev/\.piano-resume|/piano/|^write\(' "$work/calls"; then
    echo '普通进程不应访问恢复设备或写入任何内容。' >&2
    exit 1
fi
echo '已应用Android 17入口补丁。主机端拒绝普通进程，未访问恢复设备。'
