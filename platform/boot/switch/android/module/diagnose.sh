#!/system/bin/sh
# 项目：PianoSwitch
# 文件：diagnose.sh
# 作者：Codex
# 日期：2026-12-28
# 在Android完成启动后收集可见状态，保留汇总数据，不复制原始日志。
set -eu
umask 077
cd "$(dirname "$0")"
bb=/data/adb/ksu/bin/busybox
[ "$(id -u)" = 0 ] && [ -x "$bb" ] || exit 1
[ "$(getprop ro.product.device)" = piano ] && [ "$(getprop sys.boot_completed)" = 1 ] || exit 1
[ "$(readlink -f /dev/block/by-name/rescue)" = /dev/block/sda32 ] || exit 1
dev=$(cat /sys/class/block/sda32/dev)
awk -v id="$dev" '$3==id && $4=="/" && $5=="/mnt/rescue"{ok=1} END{exit !ok}' /proc/self/mountinfo
report=$("$bb" mktemp /mnt/rescue/Piano-Switch-Report.XXXXXXXX)
echo "报告 $report"
{
    echo 'PianoSwitch 检查 1.2'
    for field in state disk resume resume_offset; do
        if [ -r "/sys/power/$field" ]; then echo "$field $(cat "/sys/power/$field")"; fi
    done
    awk 'NR>1{print "交换区类型及容量KiB",$2,$3}' /proc/swaps
    for feature in /sys/fs/f2fs/features/pin_file /sys/fs/f2fs/features/encryption /sys/fs/f2fs/features/zoned; do
        if [ -r "$feature" ]; then echo "$feature $(cat "$feature")"; fi
    done
    echo 'init启动计时原值，阶段耗时和服务启动时间需分开解读'
    getprop | awk -F'[][]' '$2 ~ /^ro\.boottime\./ && tolower($2) ~ /keymint|keymaster|qsee|vold|keystore|first_stage_mount|rpmb|smcinvoke/ && $4 ~ /^[0-9]+$/ {print $2,$4}'
    ./storage-report
    "$bb" sh ./ufs-report.sh
    rc=0
    "$bb" sh ./android-check.sh || rc=$?
    echo "检查退出码 $rc"
    case "$rc" in 0|2) ;; *) exit 1 ;; esac
    echo '采集结束'
} > "$report" 2>&1
sync
cat "$report"
