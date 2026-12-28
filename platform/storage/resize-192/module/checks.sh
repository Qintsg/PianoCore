#!/system/bin/sh
# 项目：小米平板8 Pro双系统维护
# 文件：checks.sh
# 作者：Codex
# 日期：2026-12-27
# 只读检查平板、维护请求、容量和SukiSU启动配置。

piano_storage=/mnt/vendor/persist/sunuefi/storage
piano_ksud=/data/adb/ksud
piano_current=219871707136
piano_target=288591183872

# 确认Android已启动，存储目录确实位于对应挂载点。
piano_environment() {
    [ -x /system/bin/getprop ] &&
        [ "$(/system/bin/getprop ro.product.device)" = piano ] &&
        [ "$(/system/bin/getprop sys.boot_completed)" = 1 ] &&
        [ "$(id -u)" = 0 ] ||
        { echo '需要已启动的piano平板和Android Root权限。' >&2; return 1; }
    if [ ! -x "$piano_ksud" ] || ! "$piano_ksud" initrc refresh --help >/dev/null; then
        echo '当前ksud不支持刷新启动配置。' >&2
        return 1
    fi
    for piano_mount in /metadata /mnt/vendor/persist; do
        grep -Fq " $piano_mount " /proc/self/mounts ||
            { echo "缺少挂载点 $piano_mount" >&2; return 1; }
    done
}

# 发现已有任务或回执时，禁止安装器更换任何工具。
piano_idle() {
    for piano_record in "$piano_storage/grow.pending" "$piano_storage/grow.attempt" \
        /data/adb/piano-sunuefi/storage/android-expansion.json; do
        if [ -e "$piano_record" ] || [ -L "$piano_record" ]; then
            echo "已有存储维护记录 $piano_record" >&2
            return 1
        fi
    done
}

# 官方工具只读检查现有容量和下一步计划，并在管理器日志中保留完整结果。
piano_capacity() {
    "$1/bin/piano-resize-f2fs" status --expect-bytes "$piano_current" || return 1
    piano_plan=$("$1/bin/piano-resize-f2fs" check-grow --expect-bytes "$piano_target") || return 1
    printf '%s\n' "$piano_plan"
}

# ksud刷新后仅保留一个有效的modules.rc。重复导入会重复执行维护入口。
piano_imports() {
    piano_rc=
    for piano_file in /metadata/vold/ksu/modules.rc /metadata/watchdog/ksu/modules.rc /metadata/ksu/modules.rc; do
        [ -f "$piano_file" ] || continue
        [ -z "$piano_rc" ] || { echo '存在多份启动配置。' >&2; return 1; }
        piano_rc=$piano_file
    done
    [ -n "$piano_rc" ] && [ -r "$piano_rc" ] ||
        { echo '无法读取SukiSU启动配置。' >&2; return 1; }
    piano_count=$(grep -Ec '^[[:space:]]*import[[:space:]]+/metadata/sunuefi/storage-early[.]rc[[:space:]]*(#.*)?$' "$piano_rc") ||
        [ "$?" = 1 ] || return 1
    case "$piano_count" in
        0|1) return 0 ;;
        *) echo '早期维护入口重复，请检查现有模块。' >&2; return 1 ;;
    esac
}
