#!/usr/bin/env bash
# 项目：小米平板8 Pro双系统维护
# 文件：ubuntu-check.sh
# 作者：Codex
# 日期：2026-12-27
# 只读核对两项Visor引导记录、磁盘休眠能力和可能妨碍冻结的进程。
set -euo pipefail
export LC_ALL=C
errors=0
block() {
    printf '暂缓：%s\n' "$1"
    errors=$((errors + 1))
}
vars=/sys/firmware/efi/efivars
guid=4a67b082-0a4c-41cf-b6c7-440b29bb8c4f
printf '设备 %s，内核 %s\n' "$(tr -d '\000' < /proc/device-tree/model)" "$(uname -r)"
[[ $(tr -d '\000' < /proc/device-tree/model) == 'Xiaomi Pad 8 Pro' ]] || exit 1
for var in LoaderFirmwareInfo LoaderInfo LoaderEntrySelected LoaderEntries; do
    [[ -r $vars/$var-$guid ]] || { echo "无法读取 $var"; exit 1; }
    printf '%s ' "$var"
    strings -el "$vars/$var-$guid" | paste -sd ' ' -
done
[[ $(strings -el "$vars/LoaderEntrySelected-$guid") == ubuntu ]] || block '当前启动项与Ubuntu不一致。'
[[ $(strings -el "$vars/LoaderEntries-$guid" | sort) == $'hyperos\nubuntu' ]] || block '引导项有变化。'
[[ ! -e $vars/LoaderEntryOneShot-$guid ]] || block '已有EFI单次启动请求。'
if findmnt -rn -S /dev/disk/by-partlabel/sunuefi_esp >/dev/null; then
    block 'EFI分区仍处于挂载状态。'
fi
printf '电源状态 %s，磁盘模式 %s\n' "$(< /sys/power/state)" "$(< /sys/power/disk)"
grep -qw disk /sys/power/state || block '内核没有提供磁盘休眠。'
grep -qw reboot /sys/power/disk || block '没有写盘后重启的内核模式。'
printf '恢复设备 %s，偏移 %s\n' "$(< /sys/power/resume)" "$(< /sys/power/resume_offset)"
swapon --show=NAME,TYPE,SIZE,USED,PRIO
if ! swapon --noheadings --show=NAME | grep -Ev '^/dev/zram[0-9]+$' >/dev/null; then
    block '没有活动的持久交换区。'
fi
can=$(busctl --json=short call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanHibernate | jq -er '.data[0]')
printf 'logind CanHibernate = %s\n' "$can"
[[ $can == yes ]] || block '当前会话不能直接休眠。'
blocked=$(pgrep --runstates D --list-name . || [[ $? == 1 ]])
if [[ -n $blocked ]]; then
    printf '%s\n' "$blocked"
    block '发现不可中断等待，需查明是否持续阻塞。'
fi
if (( errors )); then
    printf '发现%d项阻碍。\n' "$errors"
    exit 2
fi
echo '当前基础检查通过。仍需分别验证两套系统的恢复和启动目标。'
