#!/system/bin/sh
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 ufs-report.sh
# 作者 Codex
# 日期 2026-12-28
# 只报告恢复参数标记、公开存储属性和电源目标，不修改控制器。
set -eu
# 第一阶段init读取本次bootconfig。只搜索名称，不打印参数值和设备路径。
marker=androidboot.hibernation_resume_device
if [ ! -r /proc/bootconfig ]; then
    echo "本次bootconfig无法读取，未确认「$marker」"
elif count=$(grep -Fc "$marker" /proc/bootconfig); then
    echo "本次bootconfig含「$marker」文本，未判断参数值"
elif [ "$?" = 1 ] && [ "$count" = 0 ]; then
    echo "本次bootconfig未见「$marker」文本"
else
    echo "本次bootconfig读取失败，未确认「$marker」"
fi
# 不读取混合存储布局或各逻辑单元的参数，也不输出设备标识。
for field in hybrid_die_info hybrid_free_ratio hybrid_gc_threshold vip_file_enable; do
    count=0
    for node in /sys/fs/f2fs/*/"$field"; do
        if [ -e "$node" ]; then count=$((count + 1)); fi
    done
    echo "F2FS $field 可见节点数 $count"
done
for field in fastunmap_cmd_count multi_unmap_len_max; do
    count=0
    for node in /sys/class/scsi_disk/*/"$field"; do
        if [ -e "$node" ]; then count=$((count + 1)); fi
    done
    echo "SCSI $field 可见节点数 $count"
done
driver=/sys/bus/platform/drivers/ufshcd-qcom
set -- "$driver"/*/spm_target_link_state
controller=
if [ "$#" = 1 ] && [ -r "$1" ]; then
    controller=${1%/*}
fi
# 设备及其直接依赖分开计数。驱动绑定不等于休眠恢复时能重新建立可信通信。
for name in qcom_scm shared_memory_bridge smcinvoke mem-object qcom-ice; do
    path=/sys/bus/platform/drivers/$name
    bound=0
    active=0
    for binding in "$path"/*/driver; do
        if [ "$binding" -ef "$path" ]; then bound=$((bound + 1)); fi
    done
    if [ -z "$controller" ]; then
        echo "$name 可见绑定数 $bound，无法核对UFS直接依赖"
        continue
    fi
    for link in "$controller"/supplier:*; do
        if [ "$link/supplier/driver" -ef "$path" ] && [ -r "$link/status" ]; then
            IFS= read -r status < "$link/status"
            if [ "$status" = active ]; then active=$((active + 1)); fi
        fi
    done
    echo "$name 可见绑定数 $bound，UFS直接依赖中显示active的数量 $active"
done
if [ -z "$controller" ]; then
    echo '无法确定唯一可读的UFS电源配置'
    exit 0
fi
if [ "$driver/module" -ef /sys/module/ufs_qcom ]; then
    echo 'UFS平台驱动来自模块ufs_qcom'
else
    echo '未确认UFS平台驱动的模块归属'
fi
echo 'UFS电源目标，实际冻结和恢复状态仍需由内核确认'
for field in spm_lvl spm_target_dev_state spm_target_link_state \
             rpm_lvl rpm_target_dev_state rpm_target_link_state; do
    if [ ! -r "$controller/$field" ]; then
        echo "$field 不可见"
        continue
    fi
    IFS= read -r value < "$controller/$field"
    case "$field/$value" in
        *_lvl/[0-9]|*_state/ACTIVE|*_state/UNKNOWN|*_link_state/OFF|*_link_state/HIBERN8|\
        *_link_state/BROKEN|*_dev_state/SLEEP|*_dev_state/POWERDOWN|*_dev_state/DEEPSLEEP)
            echo "$field $value" ;;
        *) echo "$field 未识别" ;;
    esac
done
