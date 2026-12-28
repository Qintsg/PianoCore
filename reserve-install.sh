#!/system/bin/sh
# 项目：PianoSwitch
# 文件：reserve-install.sh
# 作者：Codex
# 日期：2026-12-28
# 从SukiSU安装器单次预留空间，禁止写入分区表或设置启动动作。
[ "${KSU:-}" = true ] && [ "${BOOTMODE:-}" = true ] &&
    [ "${MODPATH:-}" = /data/adb/modules_update/piano_switch_space ] || exit 1
ui_print '将在/data/adb/piano-switch预留16GiB，卸载模块会保留此文件。'
set_perm "$MODPATH/reserve-android" 0 0 0700 || abort '无法设置工具权限'
/data/adb/ksu/bin/busybox sh "$MODPATH/reserve-run.sh" || abort '预留未完成，请保留报告。'
ui_print '预留检查完成，无需点重启。'
