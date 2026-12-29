#!/bin/sh
# 项目 PianoSwitch
# 文件 cold-esp.sh
# 作者 Codex
# 日期 2026-12-28
# 仅访问piano的内置ESP。正常检查以只读方式挂载，只有显式选择或本工具的待撤销内容才写入。
set -eu
umask 077
[ "$(id -u)" = 0 ] && [ "$#" = 1 ] || exit 2
case "$1" in
    check|choose-ubuntu|choose-hyperos|cancel-ubuntu|cancel-hyperos|restore) ;;
    *) exit 2 ;;
esac
arrival=/run/piano-cold-from-android-1.3.1
base=$(cd "$(dirname "$0")" && pwd -P)
if [ -x /system/bin/getprop ]; then
    case "$1" in choose-hyperos|cancel-hyperos) exit 3 ;; esac
    [ "$(/system/bin/getprop ro.product.device)" = piano ] || exit 3
    device=/dev/block/sda35
    [ "$(readlink -f /dev/block/by-name/sunuefi_esp)" = "$device" ] || exit 3
    lock=/dev/.piano-cold
    runner=/data/adb/ksu/bin/busybox
    [ -x "$runner" ] || exit 3
else
    case "$1" in
        choose-ubuntu|cancel-ubuntu) exit 3 ;;
        choose-hyperos)
            [ -d "$arrival" ] && [ ! -L "$arrival" ] &&
                [ "$(stat -c %u:%g:%a "$arrival")" = 0:0:700 ] || exit 3
            ;;
    esac
    tr '\000' '\n' < /sys/firmware/devicetree/base/compatible | grep -Fxq xiaomi,piano || exit 3
    device=/dev/sda35
    [ "$(readlink -f /dev/disk/by-partlabel/sunuefi_esp)" = "$device" ] || exit 3
    lock=/run/piano-cold
    runner=
fi
[ -b "$device" ] && [ "$(cat /sys/class/block/sda35/size)" = 1048576 ] || exit 3
grep -Fxq PARTNAME=sunuefi_esp /sys/class/block/sda35/uevent || exit 3
grep -Fxq PARTNAME=sunuefi_root /sys/class/block/sda36/uevent || exit 3
devno=$(cat /sys/class/block/sda35/dev)
rootno=$(cat /sys/class/block/sda36/dev)
[ -n "$devno" ] && [ -n "$rootno" ] || exit 3

check_free() {
    for table in /proc/self/mountinfo /proc/1/mountinfo; do
        awk -v esp="$devno" -v root="$rootno" -v android="$runner" '
            $3 == esp || (android != "" && $3 == root) { bad=1 }
            END { exit (NR==0 || bad) }
        ' "$table" || { echo 'EFI或另一系统的根分区正在使用，或无法检查挂载。' >&2; exit 4; }
    done
    holders=$(ls -A /sys/class/block/sda35/holders)
    [ -z "$holders" ] || exit 4
    if [ -n "$runner" ]; then
        holders=$(ls -A /sys/class/block/sda36/holders)
        [ -z "$holders" ] || exit 4
    fi
}
run_theme() {
    if [ -n "$runner" ]; then
        "$runner" sh "$base/cold-theme.sh" "$1" "$esp"
    else
        /bin/sh "$base/cold-theme.sh" "$1" "$esp"
    fi
}
cleanup() {
    rc=$?
    trap - EXIT HUP INT TERM
    if grep -Fq " $esp " /proc/self/mounts; then umount "$esp" || exit 5; fi
    if [ -d "$esp" ]; then rmdir "$esp" || exit 5; fi
    rmdir "$lock" || exit 5
    exit "$rc"
}
mount_esp() {
    check_free
    mount -t vfat -o "$1,nosuid,nodev,noexec,umask=077" "$device" "$esp"
    awk -v dev="$devno" -v dir="$esp" -v mode="$1" '
        $3==dev && $5==dir && index("," $6 ",", "," mode ",") { ok=1 }
        END { exit !ok }
    ' /proc/self/mountinfo
}
mkdir "$lock" || { echo '另一项切换操作尚未完成。' >&2; exit 4; }
esp=$lock/esp
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$esp"
mount_esp ro
case "$1" in
    restore|cancel-*) state=$(run_theme inspect) ;;
    *) state=$(run_theme status) ;;
esac
case "$1:$state" in
    check:original) echo '已确认本机Visor双系统菜单，无待处理的选择。'; exit 0 ;;
    restore:original) echo '菜单保持原样，没有需要还原的切换请求。'; exit 0 ;;
    choose-ubuntu:original) expect=ubuntu ;;
    choose-hyperos:original) expect=hyperos ;;
    cancel-*:original) exit 0 ;;
    restore:ubuntu|restore:hyperos|restore:legacy|restore:v13-ubuntu|restore:v13-hyperos|restore:staged|\
    cancel-ubuntu:ubuntu|cancel-hyperos:hyperos|cancel-*:staged) expect=original ;;
    *) echo "存在待处理状态 $state，停止操作。" >&2; exit 4 ;;
esac
umount "$esp"
mount_esp rw
run_theme "$1"
umount "$esp"
mount_esp ro
[ "$(run_theme inspect)" = "$expect" ] || exit 5
umount "$esp"
# 仅在本次启动确实还原过新版Android请求时启用对称的返回路径。
if [ -z "$runner" ] && [ "$1:$state" = restore:ubuntu ]; then
    mkdir "$arrival"
fi
case "$state:$expect" in
    ubuntu:original|legacy:original|v13-ubuntu:original) echo '已还原Android发起的Ubuntu临时选择。' ;;
    hyperos:original|v13-hyperos:original) echo '已还原Ubuntu发起的HyperOS临时选择。' ;;
    original:hyperos) echo '已读回HyperOS临时选择并卸载EFI。' ;;
    staged:original) echo '已清理中断的临时选择并核对原主题。' ;;
    original:ubuntu) echo '已读回Ubuntu临时选择并卸载EFI。' ;;
esac
