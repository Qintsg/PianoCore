#!/bin/sh
# 项目：小米平板8 Pro双系统维护
# 文件：esp-request.sh
# 作者：Codex
# 日期：2026-12-27
# 为配套实验版Visor登记或撤销一个启动目标。由上层管理挂载、休眠和失败回滚。
set -eu
umask 077
[ "$#" = 3 ] || exit 2
case "$1" in arm|cancel) ;; *) exit 2 ;; esac
case "$2" in ubuntu|hyperos) ;; *) exit 2 ;; esac
esp=$(cd "$3" && pwd -P)
base=$(cd "$(dirname "$0")" && pwd -P)
if [ -x /system/bin/getprop ]; then
    ref=$base/private/Visor-Piano-Once.efi
else
    ref=$base/../private/Visor-Piano-Once.efi
fi
dir=$esp/EFI/visor
marker=$dir/next-os.once
staged=$dir/next-os.new
lock=$dir/next-os.lock
[ -d "$dir" ] && [ -s "$ref" ] && [ -r "$dir/boot.conf" ] || exit 3
grep -Fq " $esp vfat " /proc/self/mounts || exit 3
cmp -s "$ref" "$esp/EFI/BOOT/BOOTAA64.EFI" || {
    echo '当前引导与实验版本不匹配，拒绝写入。' >&2
    exit 3
}
mkdir "$lock" || exit 4
trap 'rmdir "$lock"' EXIT
trap 'exit 1' HUP INT TERM
case "$1" in
    arm)
        [ ! -e "$marker" ] && [ ! -e "$staged" ] || exit 4
        [ ! -e /sys/firmware/efi/efivars/LoaderEntryOneShot-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f ] || exit 4
        (set -C; printf '%s\n' "$2" > "$staged")
        sync -f "$staged"
        mv "$staged" "$marker"
        sync -f "$dir"
        printf '%s\n' "$2" | cmp -s - "$marker"
        ;;
    cancel)
        [ -f "$marker" ] || exit 4
        printf '%s\n' "$2" | cmp -s - "$marker" || exit 4
        rm -- "$marker"
        sync -f "$dir"
        [ ! -e "$marker" ]
        ;;
esac
