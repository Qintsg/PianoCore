#!/system/bin/sh
# 项目：小米平板8 Pro双系统维护
# 文件：action.sh
# 作者：Codex
# 日期：2026-12-27
# 从模块卡片只读复查工具、启动入口与当前容量。

set -eu
base=$(cd "$(dirname "$0")" && pwd -P)
# shellcheck source=checks.sh
. "$base/checks.sh"
piano_environment
piano_idle
"$base/bin/piano-resize-f2fs" early-status || { echo '早期工具或配置与本包不一致。'; exit 1; }
piano_imports
[ "$piano_count" = 1 ] || { echo '缺少早期维护入口。'; exit 1; }
echo '已确认工具和唯一的维护入口。'
if [ -e /dev/.sunuefi-storage-late ]; then
    echo '本次开机已读取SunUEFI存储配置。'
else
    echo '本次开机尚未检测到存储配置的启动标记。'
fi
"$base/bin/piano-resize-f2fs" status
