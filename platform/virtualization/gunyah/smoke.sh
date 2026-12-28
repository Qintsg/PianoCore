#!/usr/bin/env bash
# 描述：使用本机GunyahVM组件测试无磁盘、无网络的ARM64来宾。
# 项目：Piano Gunyah
# 文件：smoke.sh
# 作者：Codex
# 日期：2026-12-27
set -euo pipefail
umask 077
export LC_ALL=C
[[ $EUID != 0 && $# == 1 && ( $1 == --prepare || $1 == --run ) ]] || exit 2
dir=$(cd "$(dirname "$0")" && pwd -P)
guest=/usr/share/gunyahvm/guest
vmm=/usr/lib/gunyahvm/crosvm/crosvm
[[ -s $guest/Image && -s $guest/initrd.img && -x $vmm && -x $dir/piano-guest-check ]]
work=$(mktemp -d /tmp/piano-guest.XXXXXXXX)
trap 'rm -r -- "$work"' EXIT
trap 'exit 130' INT TERM HUP
gzip -dc "$guest/initrd.img" | cpio -it --quiet > "$work/contents"
for name in dev/console usr/bin/dash usr/bin/uname usr/bin/sleep; do
    grep -Fxq "$name" "$work/contents"
done
"$vmm" run --help > "$work/options" 2>&1
for option in --hypervisor --protected-vm-without-firmware --hugepages --swiotlb \
              --serial --pivot-root --no-pmu --no-smt --no-usb --socket; do
    grep -Fq -- "$option" "$work/options"
done
# Linux支持串接initramfs。保留发行包原文件，追加独立的只读测试程序。
(cd "$dir" && printf '%s\n' piano-guest-check | cpio -o -H newc --quiet) > "$work/check.cpio"
cpio -it --quiet < "$work/check.cpio" | grep -Fxq piano-guest-check
cat "$guest/initrd.img" > "$work/initrd"
gzip -n -c "$work/check.cpio" >> "$work/initrd"
echo '已准备GunyahVM来宾内核、initramfs和串口测试。'
[[ $1 == --run ]] || exit 0

# GunyahVM的1和2分别表示某项未满足或未知，包括与无显示来宾无关的项目。
probe() {
    local rc=0
    gunyahvm check --json || rc=$?
    [[ $rc -le 2 ]]
}
state=$(probe)
if ! jq -e '.profile.id == "piano" and .firmware.hypervisor == true and
            (.firmware.capability_ids | length) == 1' <<< "$state" >/dev/null; then
    echo '本次启动缺少可用的Piano资源管理器，停止测试。' >&2
    exit 3
fi
findmnt -n -M /sys/firmware/devicetree/base/hypervisor -o SOURCE | grep -Fxq piano-physical-platform
/usr/libexec/piano/piano-physical-platform --verify
if jq -e '.drivers_loadable == true' <<< "$state" >/dev/null; then
    gunyahvm load
fi
probe | jq -e '.device_access and (.protected_share != null)
    and (.errors.protected_share == null)' >/dev/null
[[ -c /dev/gunyah && -r /dev/gunyah && -w /dev/gunyah ]]
locked=$(ulimit -l)
[[ $locked == unlimited || $locked -ge 1048576 ]]
awk '/^MemAvailable:/ {exit !($2 > 3145728)}' /proc/meminfo
# 限时运行普通用户的crosvm，无磁盘、网络或USB设备。
timeout --kill-after=10s 70s "$vmm" --no-syslog --log-level info run \
    --hypervisor gunyah --protected-vm-without-firmware --name gunyahvm-piano-check \
    --cpus 1 --mem 1024 --hugepages --no-pmu --no-smt --no-usb --swiotlb 128 \
    --pivot-root /usr/share/gunyahvm/crosvm/empty --socket "$work/control" \
    --serial "type=file,hardware=serial,num=1,path=$work/serial,console,earlycon" \
    --initrd "$work/initrd" --params 'rdinit=/piano-guest-check console=ttyS0 loglevel=4' \
    "$guest/Image" > "$work/vmm.log" 2>&1 &
pid=$!
trap 'if kill -0 "$pid" 2>/dev/null; then
          kill -TERM "$pid"
          wait "$pid" || echo "已请求结束测试来宾。" >&2
      fi
      rm -r -- "$work"' EXIT
for ((i=0; i<240; i++)); do
    if [[ -S $work/control && -s $work/serial ]] &&
        grep -E '^PIANO_GUEST_RUNNING aarch64 .+' "$work/serial"; then
        "$vmm" stop "$work/control"
        wait "$pid"
        echo 'ARM64来宾已进入用户空间，测试虚拟机已退出。'
        exit 0
    fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.25
done
if [[ -S $work/control ]]; then
    "$vmm" stop "$work/control"
fi
status=0
wait "$pid" || status=$?
tail -n 12 "$work/vmm.log" >&2
if [[ -s $work/serial ]]; then tail -n 10 "$work/serial" >&2; fi
echo "未收到来宾启动消息，进程退出码为$status。" >&2
exit 4
