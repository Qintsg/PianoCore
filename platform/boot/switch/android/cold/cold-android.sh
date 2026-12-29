#!/system/bin/sh
# 项目 PianoSwitch
# 文件 cold-android.sh
# 作者 Codex
# 日期 2026-12-28
# 只在机型、启动环境和Visor配置都符合本机记录时提交切换。
set -eu
umask 077
bb=/data/adb/ksu/bin/busybox
action_lock=/dev/.piano-cold-action
base=$(cd "$(dirname "$0")" && pwd -P)
case "$base" in /data/adb/modules/piano_switch_cold|/data/adb/modules_update/piano_switch_cold) ;; *) exit 2 ;; esac
[ "$#" = 1 ] && [ "$(id -u)" = 0 ] && [ -x "$bb" ] || exit 2
case "$1" in
    restore|reboot-ubuntu)
        [ "$base" = /data/adb/modules/piano_switch_cold ] || exit 2
        ;;
    check) ;;
    *) exit 2 ;;
esac
fail() {
    echo "$1" >&2
    exit 3
}
[ "$(/system/bin/getprop ro.product.device)" = piano ] || fail '机型不匹配。'
if [ "$1" = restore ]; then
    # 开机服务与执行按钮共用同一把锁，不能在选择目标后抢先撤销。
    mkdir "$action_lock" || exit 4
    trap 'rmdir "$action_lock"' EXIT
    result=$("$bb" sh "$base/cold-esp.sh" restore)
    echo "$result"
    /system/bin/log -t PianoSwitch "$result"
    exit 0
fi
[ "$(/system/bin/getprop ro.boot.slot_suffix)" = _a ] || fail '切换仅适用于已核对的A槽。'
[ "$(/system/bin/getprop sys.boot_completed)" = 1 ] || fail 'Android尚未启动完成。'
[ -x /system/bin/svc ] && [ -x /system/bin/log ] || fail '缺少Android电源管理或日志命令。'
[ "$(cat /sys/power/resume)" = 0:0 ] && [ ! -e /dev/.piano-resume ] || fail '发现休眠配置。'
[ -z "$(/system/bin/getprop sys.powerctl)" ] || fail '已有电源管理操作。'
for item in /data/adb/piano-sunuefi/storage/android-expansion.json \
        /mnt/vendor/persist/sunuefi/storage/grow.pending /mnt/vendor/persist/sunuefi/storage/grow.attempt \
        /metadata/ota/snapshot-boot /metadata/ota/snapshot-merge /cache/recovery/command \
        "$base/disable" "$base/remove"; do
    [ ! -e "$item" ] || fail "请先处理维护任务 $item"
done
[ -z "$(/system/bin/getprop sys.shutdown.requested)" ] || fail '已有系统关机请求。'
if [ "$1" = check ]; then exec "$bb" sh "$base/cold-esp.sh" check; fi
[ ! -e /data/adb/modules_update/piano_switch_cold ] || fail '切换器已有待生效的更新。'

reboot_requested() {
    case "$(/system/bin/getprop sys.powerctl)" in reboot|reboot,*) return 0 ;; esac
    case "$(/system/bin/getprop sys.shutdown.requested)" in 1*) return 0 ;; esac
    return 1
}
mkdir "$action_lock" || fail '正在处理其他切换请求。'
trap 'rmdir "$action_lock"' EXIT
"$bb" sh "$base/cold-esp.sh" check
echo '即将正常重启到Ubuntu，应用不会保留。'
undo() {
    rc=$?
    trap - EXIT HUP INT TERM
    if reboot_requested; then exit "$rc"; fi
    if "$bb" sh "$base/cold-esp.sh" cancel-ubuntu; then
        /system/bin/log -t PianoSwitch 'Android未确认重启，已撤销Ubuntu选择。'
    else
        echo '未能自动撤销，请在Visor中手动选系统。' >&2
        rc=5
    fi
    rmdir "$action_lock"
    exit "$rc"
}
trap undo EXIT
trap 'exit 1' HUP INT TERM
"$bb" sh "$base/cold-esp.sh" choose-ubuntu
/system/bin/log -t PianoSwitch 'Ubuntu临时选择已读回，正在请求Android重启。'
/system/bin/svc power reboot
reboot_requested || fail 'Android没有确认重启请求，正在撤销。'
trap - EXIT HUP INT TERM
