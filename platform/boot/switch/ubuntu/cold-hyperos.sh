#!/bin/bash
# 项目 PianoSwitch
# 文件 cold-hyperos.sh
# 作者 Codex
# 日期 2026-12-28
# 检查Visor菜单和本次启动来源，用户确认后通过系统电源管理切换到HyperOS。
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
script=$(realpath -e -- "$0")
base=${script%/*}
cd /
vars=/sys/firmware/efi/efivars
guid=4a67b082-0a4c-41cf-b6c7-440b29bb8c4f
once=$vars/LoaderEntryOneShot-$guid
die() {
    echo "$1" >&2
    exit 1
}
matches() {
    local path=$1
    shift
    printf '%s\000' "$@" | iconv -f UTF-8 -t UTF-16LE | cmp -s -i 4:0 "$path" -
}
current_menu() {
    local entries=$vars/LoaderEntries-$guid selected=$vars/LoaderEntrySelected-$guid
    matches "$vars/LoaderInfo-$guid" 'Visor 1.5.7' || die 'Visor版本已改变。'
    if matches "$entries" hyperos ubuntu; then
        matches "$selected" ubuntu || die '无法确认当前系统。'
        echo dual
    elif matches "$entries" hyperos ubuntu ubuntu-auth ubuntu-hall; then
        matches "$selected" ubuntu || matches "$selected" ubuntu-auth ||
            matches "$selected" ubuntu-hall || die '无法确认当前系统。'
        echo hall
    else
        die 'Visor菜单顺序已改变。'
    fi
}
# 只读查询用于打包前辨认当前菜单，不检查或登记启动请求。
if [[ $# == 1 && $1 == menu ]]; then
    current_menu
    exit 0
fi
[[ $EUID == 0 && $# == 1 ]] || die '需要以管理员身份检查或切换。'
case "$1" in check|reboot-hyperos) ;; *) exit 2 ;; esac
exec 9>/run/piano-switch-hyperos.lock
flock -n 9 || die '已在处理切换请求。'
[[ $(findmnt -nro SOURCE /) == /dev/sda36 ]] || die '本次未从本机Ubuntu根分区启动。'
grep -qw 'piano.boot=persistent' /proc/cmdline || die '启动环境不匹配。'
[[ $(cat /sys/power/resume) == 0:0 && ! -e /dev/mapper/piano-ubuntu ]] || die '请先检查当前休眠配置。'
[[ ! -e /system-update && ! -L /system-update && ! -e /run/systemd/shutdown/scheduled ]] || die '已有更新或关机任务。'
[[ ! -e /run/nextroot && ! -L /run/nextroot ]] || die '系统已准备切换根目录，请先完成维护。'
if [[ -e /sys/kernel/kexec_loaded ]]; then
    [[ $(cat /sys/kernel/kexec_loaded) == 0 ]] || die '系统已准备直接启动其他内核，请先完成维护。'
fi
if pgrep '^(qemu-system-|crosvm$|VBoxHeadless$|vmware-vmx$)' >/dev/null; then
    die '有虚拟机正在运行，请先正常关机。'
fi
[[ -x /usr/bin/logger ]] || die '缺少系统日志命令。'
arrival=/run/piano-cold-from-android-1.3.1
route=variable
if [[ -e $arrival || -L $arrival ]]; then
    [[ -d $arrival && ! -L $arrival && $(stat -c %u:%g:%a "$arrival") == 0:0:700 ]] ||
        die '本次启动的来源标记异常。'
    route=theme
else
    [[ -x /usr/bin/bootctl && -w $vars ]] || die '需要bootctl和可写的UEFI变量文件系统。'
fi
current_menu | cmp -s - "$base/menu" || die '本次启动菜单与切换器配置不同。'
for pending in "$vars"/{BootNext,LoaderEntryDefault,LoaderEntryOneShot,LoaderConfigTimeoutOneShot}-*; do
    [[ ! -e $pending ]] || die '已有其他启动选择。'
done
# systemctl按真实UID排除发起人的会话。让子进程回到桌面用户，父进程持锁并负责撤销。
caller=${PKEXEC_UID:-${SUDO_UID:-}}
[[ $caller =~ ^[1-9][0-9]*$ && $(id -u -- "$caller") == "$caller" ]] ||
    die '请从当前用户的桌面入口或通过sudo发起切换。'
group=$(id -g -- "$caller")
request_reboot() {
    # 始终经过固件，避免新出现的内核或根目录替换任务跳过Visor。
    setpriv --reuid="$caller" --regid="$group" --clear-groups --no-new-privs --reset-env \
        /usr/bin/env SYSTEMCTL_SKIP_AUTO_KEXEC=1 SYSTEMCTL_SKIP_AUTO_SOFT_REBOOT=1 \
        /usr/bin/systemctl --check-inhibitors=yes "$@" reboot 9>&-
}
if ! reason=$(request_reboot --dry-run 2>&1); then
    die "重启预检未通过，请检查登录会话和关机阻止项。${reason%%$'\n'*}"
fi
/bin/sh "$base/cold-esp.sh" check
if [[ $1 == check ]]; then
    echo '已确认Ubuntu入口、Visor 1.5.7和HyperOS入口。'
    if [[ $route == theme ]]; then
        echo '本次由Cold 1.3.1进入，可使用2秒返回菜单。'
    else
        echo '本次使用Visor单次启动变量。'
    fi
    echo '当前用户通过重启预检，没有写入启动目标。'
    exit 0
fi

rollback() {
    local rc=$?
    trap - EXIT HUP INT TERM
    if [[ $route == theme ]]; then
        /bin/sh "$base/cold-esp.sh" cancel-hyperos || die '临时选择未能撤销，请核对Visor菜单。'
    elif [[ -e $once ]] && matches "$once" hyperos; then
        bootctl set-oneshot '' || die '未能撤销本次HyperOS选择。'
        [[ ! -e $once ]] || die 'HyperOS选择仍在等待处理。'
    fi
    logger -t piano-switch 'HyperOS切换未完成，已检查单次选择。'
    exit "$rc"
}
[[ ! -e $once ]] || die '已有单次选择。'
trap rollback EXIT
trap 'exit 1' HUP INT TERM
if [[ $route == theme ]]; then
    /bin/sh "$base/cold-esp.sh" choose-hyperos
else
    bootctl set-oneshot hyperos
    matches "$once" hyperos || die '单次选择读回失败。'
fi
logger -t piano-switch "HyperOS选择已读回，方式 $route，正在请求Ubuntu重启。"
request_reboot
trap - EXIT HUP INT TERM
