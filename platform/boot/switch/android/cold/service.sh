#!/system/bin/sh
# 项目 PianoSwitch
# 文件 service.sh
# 作者 Codex
# 日期 2026-12-28
# 用户在Visor改选Android后，撤销之前的临时选择。
set -eu
base=$(cd "$(dirname "$0")" && pwd -P)
export ASH_STANDALONE=1
exec /data/adb/ksu/bin/busybox sh "$base/cold-android.sh" restore
