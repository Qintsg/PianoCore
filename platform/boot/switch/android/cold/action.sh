#!/system/bin/sh
# 项目 PianoSwitch
# 文件 action.sh
# 作者 Codex
# 日期 2026-12-28
# 只有用户在SukiSU Nova中明确执行本模块才请求重启。
set -eu
base=$(cd "$(dirname "$0")" && pwd -P)
export ASH_STANDALONE=1
exec /data/adb/ksu/bin/busybox sh "$base/cold-android.sh" reboot-ubuntu
