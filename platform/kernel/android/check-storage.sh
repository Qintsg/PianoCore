#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 check-storage.sh
# 作者 Codex
# 日期 2026-12-29
# 在临时输出目录以原厂配置执行Kconfig，列出没有保留下来的五项存储选项。
set -euo pipefail
umask 077
export LC_ALL=C
trap 'exit 2' ERR
if [[ $EUID == 0 || $# != 2 ]]; then
    echo '用普通账号执行 bash check-storage.sh 内核源码 原厂配置' >&2
    exit 2
fi
src=$(realpath -e "$1")
stock=$(realpath -e "$2")
[[ -x $src/scripts/config && -f $stock && -s $stock && -f $src/Makefile ]] || exit 2
features=(BLOCK_HYBRID_UFS F2FS_FS_HYBRID_UFS F2FS_VIP_FILE SCSI_DISCARD SCSI_FASTDISCARD)
work=$(mktemp -d --tmpdir=/tmp piano-storage.XXXXXXXX)
trap 'rm -r -- "$work"' EXIT
cd "$work"
cp "$stock" .config
for feature in ARM64 SCSI_UFS_CRYPTO "${features[@]}"; do
    if [[ $("$src/scripts/config" --file .config -s "$feature") != y ]]; then
        echo "输入不符合本机的原厂配置 CONFIG_$feature" >&2
        exit 2
    fi
done
make -s -C "$src" ARCH=arm64 LLVM=1 O="$work" KCONFIG_CONFIG=.config olddefconfig
[[ $("$src/scripts/config" --file .config -s ARM64) == y ]] || exit 2
status=0
for feature in "${features[@]}"; do
    actual=$("$src/scripts/config" --file .config -s "$feature")
    printf 'CONFIG_%s  y -> %s\n' "$feature" "$actual"
    if [[ $actual != y ]]; then status=1; fi
done
exit "$status"
