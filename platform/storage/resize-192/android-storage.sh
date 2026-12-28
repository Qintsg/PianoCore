#!/system/bin/sh
# 检查本机Android扩容条件，仅在明确指定install时调用已安装的官方早期维护安装程序。
# 项目：小米平板8 Pro双系统维护
# 文件：android-storage.sh
# 作者：Codex
# 日期：2026-12-27

set -eu
mode=${1:-check}
case "$mode" in
    check|install|verify) ;;
    *) echo '仅支持check、install、verify。' >&2; exit 2 ;;
esac
[ "$#" -le 1 ] || exit 2
if [ ! -x /system/bin/getprop ] || [ "$(/system/bin/getprop ro.product.device)" != piano ]; then
    echo '仅限正在运行Android的piano平板。' >&2
    exit 1
fi
[ "$(id -u)" = 0 ] && [ "$(/system/bin/getprop sys.boot_completed)" = 1 ] || {
    echo '需要Android启动完毕后的Root终端。' >&2
    exit 1
}
module=/data/adb/modules/piano_sunuefi
tool=$module/bin/piano-resize-f2fs
ksud=/data/adb/ksud
storage=/mnt/vendor/persist/sunuefi/storage
import='import /metadata/sunuefi/storage-early.rc'
if [ ! -x "$ksud" ] || [ ! -x "$tool" ] || [ ! -x "$module/bin/fsck.f2fs" ] ||
    [ ! -x "$module/bin/resize.f2fs" ] || [ -e "$module/disable" ] ||
    [ -e "$module/remove" ] || [ -d /data/adb/modules_update/piano_sunuefi ]; then
    echo '需要已启用、没有待更新且包含三个存储工具的官方SunUEFI模块。' >&2
    exit 1
fi
grep -qxF "$import" "$module/initrc/storage.rc" || {
    echo '当前模块缺少官方存储维护入口。' >&2
    exit 1
}
"$ksud" initrc --help >/dev/null
if [ "$mode" = verify ]; then
    "$tool" status --expect-bytes 288591183872 --expect-f2fs-bytes 288591183872
    exit 0
fi
"$tool" status --expect-bytes 219871707136
"$tool" check-grow --expect-bytes 288591183872
if [ "$mode" = install ]; then
    for point in /metadata /mnt/vendor/persist; do
        /data/adb/ksu/bin/busybox mountpoint -q "$point" || {
            echo "无法确认挂载点 $point" >&2
            exit 1
        }
    done
    for record in "$storage/grow.pending" "$storage/grow.attempt" /data/adb/piano-sunuefi/storage/android-expansion.json; do
        [ ! -e "$record" ] || { echo '已有扩容记录，请先核对其状态。' >&2; exit 1; }
    done
    "$tool" install-early --execute
    "$ksud" initrc refresh
fi
"$tool" early-status || { echo '早期维护组件未就绪。' >&2; exit 1; }
for rc in /metadata/vold/ksu/modules.rc /metadata/watchdog/ksu/modules.rc /metadata/ksu/modules.rc; do
    [ -s "$rc" ] || continue
    grep -qxF "$import" "$rc" || { echo '启动配置缺少维护入口。' >&2; exit 1; }
    echo '已确认存储工具和启动入口。请核对上面的F2FS目标字节数。'
    exit 0
done
echo '未找到有效的SukiSU启动配置。' >&2
exit 1
