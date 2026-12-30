#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 test-keymint-report.sh
# 作者 Codex
# 日期 2026-12-30
# 离线检查发布包内容、安装限制和实际导入的Binder接口。
set -euo pipefail
export LC_ALL=C
umask 077
[[ $# == 1 && -s $1 && $EUID != 0 ]]
work=$(mktemp -d)
trap 'rm -r -- "$work"' EXIT
here=$(cd "$(dirname "$0")" && pwd -P)
unzip -Z1 "$1" | sort > "$work/files"
diff -u - "$work/files" <<'EOF'
LICENSE
customize.sh
keymint-report
module.prop
skip_mount
EOF
unzip -p "$1" customize.sh > "$work/setup"
cmp "$work/setup" "$here/../android/module/keymint-install.sh"
busybox sh -n "$work/setup"
rc=0
env -i PATH="$PATH" busybox sh "$work/setup" || rc=$?
[[ $rc == 1 ]]
unzip -p "$1" module.prop | grep -Fx 'id=piano_keymint_report'
unzip -p "$1" keymint-report > "$work/bin"
llvm-readelf -hl "$work/bin" > "$work/elf"
grep -Eq 'Machine:[[:space:]]+AArch64$' "$work/elf"
grep -Fq '[Requesting program interpreter: /system/bin/linker64]' "$work/elf"
llvm-nm -D --undefined-only --format=just-symbols "$work/bin" | grep '@LIBBINDER_' | sort > "$work/binder"
diff -u - "$work/binder" <<'EOF'
AIBinder_decStrong@LIBBINDER_NDK
AIBinder_getExtension@LIBBINDER_NDK30
AServiceManager_checkService@LIBBINDER_NDK
AServiceManager_isDeclared@LIBBINDER_NDK31
EOF
echo 'KeyMint检查包的安装限制和Binder导入检查通过'
