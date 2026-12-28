#!/bin/sh
# 项目：PianoSwitch
# 文件：switch.sh
# 作者：Codex
# 日期：2026-12-28
# 仅在已验证两端早期恢复的设备上执行。休眠失败或恢复后清理本次请求。
set -eu
umask 077
stop() { echo "$*" >&2; exit 2; }
[ "$(id -u)" = 0 ] || stop '需要管理员权限'
base=$(cd "$(dirname "$0")" && pwd -P)
cd "$base"
if [ -x /system/bin/getprop ]; then
    assets=$base/private
    target=ubuntu
    devices=/dev/block/by-name
    run=/dev
    expected=piano-hyperos
else
    assets=$base/../private
    target=hyperos
    devices=/dev/disk/by-partlabel
    run=/run
    mapping=/dev/mapper/piano-ubuntu
    expected=piano-ubuntu
fi
share=$devices/piano_share
if [ -e "$share" ] || [ -L "$share" ] || grep -qsx PARTNAME=piano_share /sys/class/block/*/uevent; then
    [ -b "$share" ] || stop '无法定位共享卷'
    [ -x "$assets/hold-share" ] || stop '缺少共享卷保护程序'
    if [ "${1:-}" != --holding ]; then
        exec "$assets/hold-share" "$share" sh ./switch.sh --holding "$@"
    fi
    shift
    [ "/proc/$$/fd/9" -ef "$share" ] || stop '共享卷保护已丢失'
fi
if [ "$target" = ubuntu ]; then
    sh ./android-check.sh
else
    bash ../ubuntu/ubuntu-check.sh
    tr ' ' '\n' < /proc/cmdline | grep -Fxq "resume=$mapping" || stop '缺少明确的早期恢复参数'
fi
dev=$(cat /sys/power/resume)
[ "$dev" != 0:0 ] && [ "$(cat /sys/power/resume_offset)" = 0 ] || stop '需要独立恢复卷'
node=$(readlink -f "/sys/dev/block/$dev")
[ -r "$node/dm/uuid" ] || stop '缺少映射卷'
[ "$(cat "$node/dm/name")" = "$expected" ] || stop '恢复映射名称不匹配'
if [ "$target" = ubuntu ]; then
    mapping=/dev/block/$(basename "$node")
fi
grep -q '^CRYPT-LUKS' "$node/dm/uuid" || stop '需要持久加密恢复卷'
swap=$(awk 'NR>1 && $1 !~ /zram/ {print $1}' /proc/swaps)
[ -b "$mapping" ] && [ "$(readlink -f "$mapping")" = "$(readlink -f "$swap")" ] ||
    stop '活动交换区与本系统早期映射不一致'
[ -b "$swap" ] && [ "$(basename "$(readlink -f "$swap")")" = "$(basename "$node")" ] ||
    stop '活动交换区和恢复卷不匹配'
awk 'NR==FNR && $1=="MemTotal:" {ram=$2;next} $1==s && ram>0 && $3-$4>ram {ok=1} END{exit !ok}' s="$swap" /proc/meminfo /proc/swaps ||
    stop '可用交换空间不足'
[ "$#" = 1 ] && [ "$1" = --hibernate ] || stop '检查结束，未请求休眠'
[ "$(stat -c %u:%a "$assets/verified")" = 0:600 ] || stop '未完成双向验证'
printf '%s\n' "$target $(uname -r) $(cat "$node/dm/uuid")" | cmp -s - "$assets/verified" ||
    stop '尚未记录两端恢复验证'
esp=$(readlink -f "$devices/sunuefi_esp")
[ -b "$esp" ] || stop '缺少EFI'
id=$(cat "/sys/class/block/$(basename "$esp")/dev")
for table in /proc/1/mountinfo /proc/self/mountinfo; do
    awk -v id="$id" '$3==id{exit 1}' "$table" || stop 'EFI已挂载'
done
lock=$run/piano-switch.lock
mounted=0
armed=0
previous=$(sed -n 's/.*\[\([^]]*\)\].*/\1/p' /sys/power/disk)
[ -n "$previous" ] || exit 2
mkdir "$lock"
attach() {
    mount -t vfat -o nosuid,nodev,noexec,umask=0077 "$esp" "$lock"
    mounted=1
}
detach() {
    umount "$lock"
    mounted=0
}
cleanup() {
    trap - EXIT HUP INT TERM
    if [ "$armed" = 1 ]; then
        [ "$mounted" = 1 ] || attach
        if [ -e "$lock/EFI/visor/next-os.once" ]; then
            sh ./esp-request.sh cancel "$target" "$lock"
        fi
        echo "$previous" > /sys/power/disk
    fi
    [ "$mounted" = 0 ] || detach
    rmdir "$lock"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [ "$target" = hyperos ]; then
    loginctl lock-sessions
    sleep 1
    for session in $(loginctl list-sessions --no-legend | awk '{print $1}'); do
        case "$(loginctl show-session "$session" -p Type --value)" in
            x11|wayland) [ "$(loginctl show-session "$session" -p LockedHint --value)" = yes ] || stop '桌面没有锁定' ;;
        esac
    done
fi
attach
sh ./esp-request.sh arm "$target" "$lock"
armed=1
detach
echo reboot > /sys/power/disk
sync
echo disk > /sys/power/state
