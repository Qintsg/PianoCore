#!/system/bin/sh
# 项目：PianoSwitch
# 文件：android-check.sh
# 作者：Codex
# 日期：2026-12-28
# 只读核对Android早期恢复条件。返回0仅表示基础条件齐全。
set -eu
[ "$(id -u)" = 0 ] && [ -x /system/bin/getprop ] || exit 1
[ "$(/system/bin/getprop ro.product.device)" = piano ] || exit 1
[ "$(/system/bin/getprop sys.boot_completed)" = 1 ] || exit 1
echo '以下是开机后的状态，不能证明首次挂载前已可用。'
echo "槽位 $(getprop ro.boot.slot_suffix)，内核 $(uname -r)"
awk '$2=="/data" || $2=="/metadata" {print $2,$3,$1}' /proc/mounts
df -k /data
if [ -x ./pin-query ]; then
    ./pin-query || echo "固定状态查询退出码 $?"
else
    echo '未找到可执行的固定状态查询工具'
fi
for mod in qcom_scm qseecom_proxy si_core_module mem_object smcinvoke_dlkm; do
    if [ -d "/sys/module/$mod" ]; then echo "$mod 可见"; else echo "$mod 未见"; fi
done
for node in /dev/smcinvoke /dev/qseecom /dev/tee0 /dev/device-mapper /dev/mapper/control; do
    if [ -c "$node" ]; then echo "$node 可见"; else echo "$node 未见"; fi
done
if command -v service >/dev/null; then
    service check android.hardware.security.keymint.IKeyMintDevice/default || echo 'KeyMint查询失败'
fi
for path in /sys/fs/f2fs/*/features /sys/fs/f2fs/*/gc_pin_file_thresh; do
    if [ -r "$path" ]; then echo "$path $(cat "$path")"; fi
done
for tool in gsid image_manager cryptsetup; do
    if command -v "$tool" >/dev/null; then echo "$tool 可见"; fi
done
errors=0
block() {
    echo "暂缓：$1"
    errors=$((errors + 1))
}
[ -b /dev/block/by-name/sunuefi_esp ] || block '缺少EFI分区'
[ -e /sys/power/piano_resume ] || block '缺少受保护的早期恢复入口'
if ! IFS= read -r offset < /sys/power/resume_offset || [ "$offset" != 0 ]; then
    block '恢复卷要求零偏移'
fi
grep -qw disk /sys/power/state || block '内核未提供磁盘休眠'
grep -qw reboot /sys/power/disk || block '休眠后不能重启'
marker=/dev/.piano-resume
if ! IFS= read -r resume < /sys/power/resume ||
    ! printf '%s\n' "$resume" | grep -Eq '^[1-9][0-9]*:(0|[1-9][0-9]*)$' ||
    [ ! -d "/sys/dev/block/$resume" ]; then
    block '缺少有效的恢复设备'
elif [ ! -f "$marker" ] || [ -L "$marker" ] || [ ! -r "$marker" ] ||
    ! printf '%s\n' "$resume" | cmp -s - "$marker"; then
    block '未确认早期启动已识别当前恢复卷'
fi
awk 'NR>1 && $1 !~ /zram/ {ok=1} END {exit !ok}' /proc/swaps || block '缺少持久交换区'
for file in /mnt/vendor/persist/sunuefi/storage/grow.pending \
            /mnt/vendor/persist/sunuefi/storage/grow.attempt \
            /data/adb/piano-sunuefi/storage/android-expansion.json; do
    [ ! -e "$file" ] || block '存在存储维护记录'
done
[ "$errors" = 0 ] || exit 2
echo '仍须实测加密数据解锁、外设恢复及引导请求。'
