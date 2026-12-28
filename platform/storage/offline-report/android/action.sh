#!/system/bin/sh
# 项目：小米平板8 Pro双系统维护
# 文件：action.sh
# 作者：Codex
# 日期：2026-12-27
# 仅读取内核提供的状态，不挂载EFI分区，不保存原始设备树或用户数据。

set -eu
if [ ! -x /system/bin/getprop ] || [ "$(id -u)" != 0 ] ||
    [ "$(/system/bin/getprop ro.product.device)" != piano ] ||
    [ "$(/system/bin/getprop sys.boot_completed)" != 1 ]; then
    echo '需要在已启动的piano平板Android系统内以Root运行。' >&2
    exit 1
fi

# 仅打印列出的电源管理属性。
power_value() {
    if [ -r "/sys/power/$1" ]; then
        printf '%s = %s\n' "$1" "$(cat "/sys/power/$1")"
    else
        echo "$1 不可读"
    fi
}

# 检查节点存在性，不直接打开任何设备。
has_path() {
    if [ -e "$1" ]; then echo "可见 $1"; else echo "未见 $1"; fi
}

echo "Android $(/system/bin/getprop ro.build.version.release) / $(uname -r) / 槽位$(/system/bin/getprop ro.boot.slot_suffix)"
echo '【磁盘休眠】'
for name in state disk resume resume_offset image_size; do power_value "$name"; done
if [ -r /proc/bootconfig ] && grep -q '^androidboot[.]hibernation_resume_device[[:space:]]*=' /proc/bootconfig; then
    echo '启动配置含休眠恢复设备参数'
else
    echo '未读到休眠恢复设备参数'
fi
if [ -n "$(/system/bin/getprop ro.boot.hibernation_resume_device)" ]; then
    echo 'Android已发布恢复设备属性'
fi
if [ -r /proc/swaps ]; then
    awk 'NR>1 {if ($1 ~ /zram/) z++; else p++} END {printf "zram %d，其他交换区 %d\n", z, p}' /proc/swaps
fi
echo '【系统选择】'
has_path /dev/block/by-name/sunuefi_esp
has_path /sys/firmware/efi
if grep -q ' efivarfs ' /proc/self/mounts; then echo 'efivarfs已挂载'; else echo '未发现efivarfs挂载'; fi
if [ -r /proc/device-tree/model ]; then echo 'Android可读取运行时设备树'; fi
echo '【硬件虚拟化】'
has_path /dev/kvm
has_path /dev/gunyah
echo "受保护虚拟机声明 $(/system/bin/getprop ro.boot.hypervisor.protected_vm.supported)"
tree=/sys/firmware/devicetree/base/hypervisor
if [ -d "$tree" ]; then
    echo '存在/hypervisor'
    find "$tree" -name compatible -type f | while IFS= read -r prop; do
        if tr '\000' '\n' < "$prop" | grep -Eq '^(qcom,)?gunyah-resource-manager$'; then
            dir=${prop%/*}
            echo '找到Gunyah资源管理器'
            for item in reg interrupts status; do
                if [ -r "$dir/$item" ]; then
                    echo "RM $item 长度 $(wc -c < "$dir/$item")"
                else
                    echo "RM $item 未提供"
                fi
            done
        fi
    done
    if [ -e "$tree/qcom,gunyah-vm/qcom,vmid" ]; then echo '找到Gunyah VMID属性'; fi
else
    echo '当前环境未见/hypervisor'
fi
echo '检查只报告可见的接口，未执行休眠、切换或虚拟机启动。'
