#!/system/bin/sh
# 项目：PianoSwitch
# 文件：reserve-run.sh
# 作者：Codex
# 日期：2026-12-28
# 只操作固定私有目录，重复导入只检查已有文件。
set -eu
umask 077
bb=/data/adb/ksu/bin/busybox
[ "$(id -u)" = 0 ] && [ -x "$bb" ] && [ -x /system/bin/getprop ] || exit 1
[ "$(getprop ro.product.device)" = piano ] && [ "$(getprop sys.boot_completed)" = 1 ] || exit 1
[ "$(readlink -f /dev/block/by-name/rescue)" = /dev/block/sda32 ] || exit 1
dev=$(cat /sys/class/block/sda32/dev)
awk -v id="$dev" '$3==id && $4=="/" && $5=="/mnt/rescue"{ok=1} END{exit !ok}' /proc/self/mountinfo
report=$("$bb" mktemp /mnt/rescue/Piano-Space.XXXXXXXX)
echo "报告 $report"
trap 'sync; cat "$report"' EXIT
tool=$(cd "$(dirname "$0")" && pwd -P)/reserve-android
dir=/data/piano-switch
old=/data/adb/piano-switch
(
    set -e
    echo "PianoSwitch Space 1.1 $(getprop ro.boot.slot_suffix) $(uname -r)"
    awk '$2=="/data" && $3=="f2fs"{ok=1;print $1,$3} END{exit !ok}' /proc/mounts
    df -k /data
    [ -c /dev/device-mapper ] || { echo '缺少Android映射控制节点'; exit 1; }
    for file in /data/adb/piano-sunuefi/storage/android-expansion.json \
        /mnt/vendor/persist/sunuefi/storage/grow.pending /mnt/vendor/persist/sunuefi/storage/grow.attempt; do
        if [ -e "$file" ]; then echo '存在存储维护任务'; exit 1; fi
    done
    [ ! -L "$old" ] && [ ! -L "$dir" ] || exit 1
    if [ -d "$old" ]; then
        echo '检查原目录'
        (cd "$old" && "$tool" policy) || exit 1
        if [ -e "$old/hyperos.img" ] || [ -L "$old/hyperos.img" ]; then
            echo '原目录已有文件，禁止重复分配'
            exit 1
        fi
    fi
    echo '检查独立目录'
    if [ ! -e "$dir" ]; then mkdir -m 700 "$dir"; fi
    cd "$dir"
    [ "$(pwd -P)" = "$dir" ]
    [ "$(stat -c %d .)" = "$(stat -c %d /data)" ]
    if [ -e hyperos.img ]; then
        "$tool" inspect
    else
        "$tool" reserve
    fi
    df -k /data
    echo '预留检查完成，文件未激活。'
) > "$report" 2>&1
