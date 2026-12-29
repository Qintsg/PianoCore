#!/system/bin/sh
# 项目：PianoSwitch
# 文件：diagnose-install.sh
# 作者：Codex
# 日期：2026-12-28
# 仅在SukiSU管理器导入时执行报告采集。
[ "${KSU:-}" = true ] && [ "${BOOTMODE:-}" = true ] &&
    [ "${MODPATH:-}" = /data/adb/modules_update/piano_switch_report ] || exit 1
set_perm "$MODPATH/pin-query" 0 0 0755 || abort '无法配置只读查询工具'
set_perm "$MODPATH/storage-report" 0 0 0755 || abort '无法配置挂载检查工具'
/data/adb/ksu/bin/busybox sh "$MODPATH/diagnose.sh" || abort '未完成采集，请保留报告'
ui_print '已保存报告。检查退出码2代表休眠条件未满足。请勿点击重启按钮。'
