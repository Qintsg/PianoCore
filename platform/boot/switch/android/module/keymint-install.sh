#!/system/bin/sh
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 keymint-install.sh
# 作者 Codex
# 日期 2026-12-30
# 仅在SukiSU Nova导入时读取默认KeyMint服务的Binder元数据。
[ "${KSU:-}" = true ] && [ "${BOOTMODE:-}" = true ] &&
    [ "${MODPATH:-}" = /data/adb/modules_update/piano_keymint_report ] || exit 1
[ "$(/system/bin/getprop ro.product.device)" = piano ] || abort '仅支持小米平板8 Pro'
[ "$(/system/bin/getprop sys.boot_completed)" = 1 ] || abort '请等Android启动完成'
bb=/data/adb/ksu/bin/busybox
[ -x "$bb" ] || abort '缺少SukiSU的BusyBox'
set_perm "$MODPATH/keymint-report" 0 0 0700 || abort '无法配置查询程序'
ui_print '正在检查默认KeyMint实例的附加扩展'
# 采用Android 17 dumpsys的默认诊断时限，超时不能当作没有扩展。
rc=0
result=$("$bb" timeout 10 "$MODPATH/keymint-report") || rc=$?
[ -z "$result" ] || ui_print "$result"
[ "$rc" = 0 ] && [ -n "$result" ] || abort "未完成检查，退出码 $rc"
ui_print '请保留以上两行结果。无需重启，可以移除此模块。'
