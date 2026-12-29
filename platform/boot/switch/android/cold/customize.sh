#!/system/bin/sh
# 项目 PianoSwitch
# 文件 customize.sh
# 作者 Codex
# 日期 2026-12-28
# 导入时只读检查机型、启动和挂载条件，保留用户的当前会话。
ui_print 'PianoSwitch · 重启到Ubuntu'
ui_print '请确认Ubuntu端已安装Cold 1.3.1，才能还原本版的临时选择。'
[ "${KSU:-}" = true ] && [ "${BOOTMODE:-}" = true ] || abort '请在Android内通过SukiSU Nova导入。'
[ "${MODPATH:-}" = /data/adb/modules_update/piano_switch_cold ] || abort '安装目录不匹配。'
bb=/data/adb/ksu/bin/busybox
[ -x "$bb" ] || abort '缺少SukiSU BusyBox。'
for name in action.sh service.sh cold-android.sh cold-esp.sh cold-theme.sh; do
    set_perm "$MODPATH/$name" 0 0 0700 || abort '设置脚本权限失败。'
done
ASH_STANDALONE=1 "$bb" sh "$MODPATH/cold-android.sh" check || abort '预检失败，未设置启动目标。'
if [ "${KSU_HAS_HOT_INSTALL:-}" = true ]; then
    export MODULE_HOT_INSTALL_REQUEST=true
    ui_print '已申请立即启用，是否生效请看管理器结果。'
fi
ui_print '导入仅检查，不会切换。保存工作后点本模块的执行按钮才会重启到Ubuntu。'
