#!/usr/bin/env bash
# 项目：小米平板8 Pro双系统维护
# 文件：test-request.sh
# 作者：Codex
# 日期：2026-12-27
# 仅在内存中的临时回环FAT副本中验证BusyBox及Ubuntu两种命令环境的交接操作。
set -euo pipefail
[[ $EUID != 0 && $# == 1 && -d $1 ]]
esp=$(realpath "$1")
loop=$(findmnt -n -o SOURCE --mountpoint "$esp")
[[ $loop =~ ^/dev/loop[0-9]+$ ]]
backing=$(losetup --noheadings --output BACK-FILE "$loop")
[[ $backing == /dev/shm/piano-switch.*/loop.img && -f $backing ]]
[[ $(findmnt -n -o FSTYPE -T "$backing") == tmpfs ]]
[[ $(findmnt -n -o FSTYPE --mountpoint "$esp") == vfat ]]
base=$(cd "$(dirname "$0")/.." && pwd -P)
action=$base/runtime/esp-request.sh
marker=$esp/EFI/visor/next-os.once
[[ ! -e $marker && ! -e $esp/EFI/visor/next-os.lock && ! -e $esp/EFI/visor/next-os.new ]]
status=0
bash "$action" arm hyperos "$esp" || status=$?
[[ $status == 3 && ! -e $marker ]]
loader=$esp/EFI/BOOT/BOOTAA64.EFI
save=$(mktemp /dev/shm/visor-original.XXXXXXXX)
cp "$loader" "$save"
trap 'cp "$save" "$loader" && cmp "$save" "$loader" && rm -- "$save"' EXIT
cp "$base/private/Visor-Piano-Once.efi" "$loader"
for os in ubuntu hyperos; do
    if [[ $os == ubuntu ]]; then
        shell=(busybox ash)
        other=hyperos
    else
        shell=(/bin/sh)
        other=ubuntu
    fi
    "${shell[@]}" "$action" arm "$os" "$esp"
    for attempt in arm cancel; do
        status=0
        "${shell[@]}" "$action" "$attempt" "$other" "$esp" || status=$?
        [[ $status == 4 ]]
    done
    printf '%s\n' "$os" | cmp - "$marker"
    "${shell[@]}" "$action" cancel "$os" "$esp"
    [[ ! -e $marker && ! -e $esp/EFI/visor/next-os.lock ]]
    echo "已验证 $os 的请求、拒绝覆盖及撤销。"
done
