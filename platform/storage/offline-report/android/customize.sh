#!/system/bin/sh
# 项目：小米平板8 Pro双系统维护
# 文件：customize.sh
# 作者：Codex
# 日期：2026-12-27
# 在SukiSU Nova安装窗口直接显示检查结果，不安装开机脚本。
if [ "${KSU:-}" != true ] || [ "${BOOTMODE:-}" != true ] ||
    [ "${MODPATH:-}" != /data/adb/modules_update/piano_sleep_check ]; then
    echo '请在启动完成后从SukiSU Nova导入。' >&2
    exit 1
fi
set_perm "$MODPATH/action.sh" 0 0 0755 || abort '无法设置检查程序权限。'
/data/adb/ksu/bin/busybox sh "$MODPATH/offline.sh" || abort '检查中止，请保留/mnt/rescue下的报告。'
if [ "${KSU_HAS_HOT_INSTALL:-}" = true ]; then
    export MODULE_HOT_INSTALL_REQUEST=true
fi
ui_print '检查完成，可直接保存安装日志。无需点重启。'
