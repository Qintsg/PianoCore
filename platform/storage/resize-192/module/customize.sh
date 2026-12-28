#!/system/bin/sh
# 项目：小米平板8 Pro双系统维护
# 文件：customize.sh
# 作者：Codex
# 日期：2026-12-27
# 由SukiSU Nova在导入时调用一次，安装官方维护程序和唯一的启动入口。

if [ "${KSU:-}" != true ] || [ "${BOOTMODE:-}" != true ] ||
    [ "${MODPATH:-}" != /data/adb/modules_update/piano_storage_prep ]; then
    echo '请在正常启动的Android中通过SukiSU Nova导入此ZIP。' >&2
    exit 1
fi
# shellcheck source=checks.sh
. "$MODPATH/checks.sh" || abort '无法读取检查脚本。'
piano_environment || abort '当前系统不满足安装条件。'
piano_idle || abort '请先核对已有的存储维护记录。'
[ ! -d /data/adb/modules_update/piano_sunuefi ] || abort 'SunUEFI有待安装的更新，请勿同时修改。'
for piano_flag in disable remove; do
    [ ! -e "/data/adb/modules/piano_storage_prep/$piano_flag" ] ||
        abort '此模块已被停用或标记移除，请先恢复启用。'
done
for piano_bin in piano-resize-f2fs fsck.f2fs resize.f2fs; do
    set_perm "$MODPATH/bin/$piano_bin" 0 0 0755 || abort "无法配置 $piano_bin"
done
set_perm "$MODPATH/action.sh" 0 0 0755 || abort '无法配置复查脚本。'
piano_tool=$MODPATH/bin/piano-resize-f2fs

ui_print '正在检查userdata、加密映射及F2FS目标容量…'
piano_expected=$(cat "$MODPATH/expected-plan.json") || abort '缺少目标容量参数。'
piano_capacity "$MODPATH" || abort '本机容量预检未通过，未安装维护组件。'

# 不覆盖来自其他版本的有效配置或未完成的安装。
if "$piano_tool" early-status; then
    ui_print '现有维护工具与本包一致，直接复用。'
else
    for piano_path in "$piano_storage/piano-resize-f2fs" "$piano_storage/fsck.f2fs" \
        "$piano_storage/resize.f2fs" /metadata/sunuefi/storage-early.rc; do
        if [ -e "$piano_path" ] || [ -L "$piano_path" ]; then
            abort "发现已有的其他版本或不完整配置，保留原文件 $piano_path"
        fi
    done
    piano_idle || abort '已有维护任务，取消安装。'
    ui_print '正在安装SunUEFI早期存储工具…'
    "$piano_tool" install-early --execute || abort '安装未完成，请保留日志并检查persist和metadata。'
    "$piano_tool" early-status || abort '安装后的工具或配置未通过回读检查。'
fi

# 本模块的入口尚在entry目录。让Nova先收集其他模块的有效配置。
"$piano_ksud" initrc refresh || abort '工具已就绪，未能刷新SukiSU启动配置。'
piano_imports || abort '工具已就绪，未能确认SukiSU启动配置。'
if [ "$piano_count" = 0 ]; then
    mv "$MODPATH/entry" "$MODPATH/initrc" || abort '无法启用本模块的维护入口。'
    if ! "$piano_ksud" initrc refresh || ! piano_imports || [ "$piano_count" != 1 ]; then
        if ! mv "$MODPATH/initrc" "$MODPATH/entry" || ! "$piano_ksud" initrc refresh; then
            ui_print '未能恢复启动配置，请保留日志。'
        fi
        abort 'SukiSU未能登记唯一的维护入口。'
    fi
    ui_print '已登记维护入口，请保持本模块启用。'
else
    ui_print '已复用现有维护入口，请保持提供入口的模块启用。'
fi

# 支持热安装的Nova可立即显示只读复查按钮。
if [ "${KSU_HAS_HOT_INSTALL:-}" = true ]; then
    export MODULE_HOT_INSTALL_REQUEST=true
fi
ui_print '存储工具已就绪，已确认唯一的启动入口。'
# 工具可在容量受限时正常安装。只有完整输出相符才报告足额。
if [ "$piano_plan" = "$piano_expected" ]; then
    ui_print '容量预检通过，F2FS元数据可覆盖增加64GiB后的目标。'
else
    ui_print '未确认F2FS可用满新增的64GiB。请保留上方结果，暂勿迁移。'
fi
ui_print '未创建扩容任务，无需立即重启。'
