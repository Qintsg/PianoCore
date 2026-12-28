#!/usr/bin/env bash
# 项目：小米平板8 Pro双系统维护
# 文件：test-esp.sh
# 作者：Codex
# 日期：2026-12-27
# 用临时FAT副本演练两种目标的读写和清除，拒绝直接访问块设备。

set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 1 && -f $1 && ! -L $1 ]] || exit 1
base=$(cd "$(dirname "$0")/.." && pwd -P)
work=$(mktemp -d /dev/shm/piano-esp.XXXXXXXX)
trap 'rm -r -- "$work"' EXIT
img=$work/esp.img
cp -- "$1" "$img"
[[ $(stat -c %s "$img") == 536870912 ]]
cc -std=c17 -O2 -Wall -Wextra -Werror "$base/uefi/route-check.c" -o "$work/route-check"
marker=::/EFI/visor/next-os.once
mcopy -i "$img" ::/EFI/visor/boot.conf "$work/before.conf"
if mdir -i "$img" "$marker" >/dev/null 2>&1; then echo '已有未消费的请求。' >&2; exit 1; fi
mcopy -i "$img" "$base/private/Visor-Piano-Once.efi" ::/EFI/visor/once-test.efi
for entry in hyperos ubuntu; do
    printf '%s\n' "$entry" > "$work/next"
    mcopy -i "$img" "$work/next" "$marker"
    selected=$(mtype -i "$img" "$marker" | "$work/route-check")
    [[ $selected == "$entry" ]]
    mdel -i "$img" "$marker"
    if mdir -i "$img" "$marker" >/dev/null 2>&1; then exit 1; fi
    echo "已写入、读回并清除 $selected"
done
for invalid in '' Ubuntu 'ubuntu ' 'ubuntuX' 'hyperosX' 'ubuntu/..' 'other'; do
    status=0
    printf '%s\n' "$invalid" | "$work/route-check" || status=$?
    [[ $status == 1 ]]
done
echo '已拒绝空请求、错误大小写、附加字符和未知目标。'
mcopy -i "$img" ::/EFI/visor/boot.conf "$work/after.conf"
cmp "$work/before.conf" "$work/after.conf"
fsck.fat -n "$img"
