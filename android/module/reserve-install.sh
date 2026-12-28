#!/system/bin/sh
# 项目：PianoSwitch
# 文件：reserve-install.sh
# 作者：Codex
# 日期：2026-12-28
# 从SukiSU安装器单次预留空间，禁止写入分区表或设置启动动作。
ui_print 'PianoSwitch Space v1.2，预留16GiB，卸载模块保留文件'
[ "${KSU:-}" = true ] || abort 'v1.2 需要SukiSU或KernelSU'
[ "${BOOTMODE:-}" = true ] || abort 'v1.2 请在Android正常启动后导入'
[ "${MODPATH:-}" = /data/adb/modules_update/piano_switch_space ] || abort 'v1.2 安装目录不匹配'
set_perm "$MODPATH/reserve-android" 0 0 0700 || abort '无法设置工具权限'
bb=/data/adb/ksu/bin/busybox
[ -x "$bb" ] || abort 'v1.2 未找到管理器BusyBox'
"$bb" sh "$MODPATH/reserve-run.sh" || abort "v1.2 退出码 $?，请查看上方失败步骤。"
ui_print 'v1.2 预留检查完成，无需点重启。'
