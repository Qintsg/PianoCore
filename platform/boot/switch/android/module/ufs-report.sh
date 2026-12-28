#!/system/bin/sh
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 ufs-report.sh
# 作者 Codex
# 日期 2026-12-28
# 仅记录驱动公开的电源目标，不修改控制器，不把目标当作实际恢复证据。
set -eu
driver=/sys/bus/platform/drivers/ufshcd-qcom
set -- "$driver"/*/spm_target_link_state
if [ "$#" != 1 ] || [ ! -r "$1" ]; then
    echo '无法确定唯一可读的UFS电源配置'
    exit 0
fi
controller=${1%/*}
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
