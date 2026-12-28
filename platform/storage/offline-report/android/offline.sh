#!/system/bin/sh
# 项目：小米平板8 Pro双系统维护
# 文件：offline.sh
# 作者：Codex
# 日期：2026-12-28
# 只读检查Android存储配置和未挂载的Ubuntu，向rescue卷写入检查报告。
set -eu
umask 077
base=$(cd "$(dirname "$0")" && pwd -P)
. "$base/checks.sh"
piano_environment
bb=/data/adb/ksu/bin/busybox
store=/data/adb/modules/piano_storage_prep
root=/dev/block/by-name/sunuefi_root
[ -b "$root" ] && [ -b /dev/block/by-name/rescue ] || exit 1
[ "$(readlink -f "$root")" = /dev/block/sda36 ] || exit 1
[ "$(cat /sys/class/block/sda36/size)" = 536870912 ] || exit 1
rescue=$(basename "$(readlink -f /dev/block/by-name/rescue)")
dev=$(cat "/sys/class/block/$rescue/dev")
awk -v id="$dev" '$3==id && $4=="/" && $5=="/mnt/rescue" {seen=1} END{exit !seen}' /proc/self/mountinfo
report=$("$bb" mktemp /mnt/rescue/Piano-Report.XXXXXXXX)
echo "报告 $report"
(
    "$bb" sh "$base/action.sh"
    echo '【Android扩容】'
    piano_idle
    [ -x "$store/bin/piano-resize-f2fs" ]
    [ ! -e "$store/disable" ] && [ ! -e "$store/remove" ] || exit 1
    "$store/bin/piano-resize-f2fs" early-status >/dev/null
    piano_imports
    [ "$piano_count" = 1 ]
    echo '唯一入口已确认'
    if [ -e /dev/.sunuefi-storage-late ]; then echo '已运行late-fs'; else echo '未见late-fs标记'; fi
    "$store/bin/piano-resize-f2fs" status --expect-bytes "$piano_current" >/dev/null
    plan=$("$store/bin/piano-resize-f2fs" check-grow --expect-bytes "$piano_target")
    [ "$plan" = "$(cat "$store/expected-plan.json")" ]
    echo "容量预检通过 $piano_target"
    echo '【Ubuntu离线检查】'
    id=$(cat /sys/class/block/sda36/dev)
    for table in /proc/1/mountinfo /proc/self/mountinfo; do
        awk -v id="$id" '$3==id {used=1} END{exit used}' "$table"
    done
    holders=$(ls -A /sys/class/block/sda36/holders)
    [ -z "$holders" ]
    export LC_ALL=C
    for tool in e2fsck resize2fs sgdisk; do
        if command -v "$tool" >/dev/null; then echo "可用 $tool"; else echo "缺少 $tool"; fi
    done
    if command -v e2fsck >/dev/null; then
        echo '检查ext4，仅读取'
        e2fsck -fn "$root" >/dev/null 2>&1 || { echo 'ext4只读检查未通过'; exit 1; }
        echo 'ext4检查通过'
    fi
    if command -v resize2fs >/dev/null; then
        echo '估算ext4最小块数'
        resize2fs -P "$root"
    fi
    echo '检查结束'
) >"$report" 2>&1
"$bb" sync
cat "$report"
