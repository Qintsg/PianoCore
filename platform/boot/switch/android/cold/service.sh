#!/system/bin/sh
# 项目 PianoSwitch
# 文件 service.sh
# 作者 Codex
# 日期 2026-12-28
# Android启动后还原本次进入或手动改选前的Visor主题。
set -eu
base=$(cd "$(dirname "$0")" && pwd -P)
export ASH_STANDALONE=1
exec /data/adb/ksu/bin/busybox sh "$base/cold-android.sh" restore
