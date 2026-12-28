#!/system/bin/sh
# 项目：PianoSwitch
# 文件：action.sh
# 作者：Codex
# 日期：2026-12-28
# 未完成实机验证时只运行检查。
set -eu
cd "$(dirname "$0")"
if [ -f private/verified ]; then
    exec sh ./switch.sh --hibernate
fi
exec sh ./switch.sh
