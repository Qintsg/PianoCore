#!/bin/sh
# 项目 PianoSwitch
# 文件 cold-theme.sh
# 作者 Codex
# 日期 2026-12-28
# 只在已挂载的Visor卷上替换本机已确认的主题配置。入口、引导程序和根分区保持原样。
set -eu
umask 077
[ "$#" = 2 ] || exit 2
base=$(cd "$(dirname "$0")" && pwd -P)
esp=$(cd "$2" && pwd -P)
case "$1" in inspect|status|choose-ubuntu|restore) ;; *) exit 2 ;; esac
grep -Fq " $esp vfat " /proc/self/mounts || exit 3
cd "$esp"

fail() {
    echo "$1" >&2
    exit 3
}
theme=EFI/visor/themes/twilight.conf
stage=EFI/visor/themes/piano.tmp
stock=$base/stock-theme.conf
next=$base/ubuntu-theme.conf
[ -s "$stock" ] && [ -s "$next" ] && [ -s "$base/profile.sha256" ] || exit 3
[ -f "$theme" ] || fail '缺少原主题，停止操作。'
if cmp -s "$stock" "$theme"; then
    current=original
elif cmp -s "$next" "$theme"; then
    current=ubuntu
else
    fail '主题已被修改，保留现场。'
fi
if [ -e "$stage" ]; then
    [ -f "$stage" ] || fail '暂存路径冲突。'
    cmp -s "$stock" "$stage" || cmp -s "$next" "$stage" || fail '暂存内容未知，保留现场。'
    staged=yes
else
    staged=no
fi

# 恢复只撤销自己的精确内容，允许在升级导致其他文件变动后撤销。
if [ "$1" = status ] || [ "$1" = choose-ubuntu ]; then
    # 只核对这四个固定路径，缺行、多行或名称不同的清单不能通过。
    records=$(sha256sum EFI/BOOT/BOOTAA64.EFI EFI/tools/AndroidBoot.efi \
        EFI/tools/PianoGunyah.efi EFI/visor/boot.conf) || fail '无法读取引导文件。'
    printf '%s\n' "$records" | cmp -s - "$base/profile.sha256" ||
        fail '引导文件已变化，请重新核对本机启动配置。'
    for item in EFI/piano/Image EFI/piano/initrd.img EFI/piano/piano.dtb; do
        [ -s "$item" ] && [ -f "$item" ] || fail "缺少Ubuntu引导文件 $item。"
    done
    for item in EFI/visor/next-os.once EFI/visor/next-os.new EFI/visor/next-os.lock; do
        [ ! -e "$item" ] || fail '已有其他启动请求。'
    done
fi
case "$1" in
    inspect|status)
        if [ "$staged" = yes ]; then echo staged; else echo "$current"; fi
        exit 0
        ;;
    choose-ubuntu)
        [ "$current" = original ] && [ "$staged" = no ] || fail '已经有选择或暂存文件。'
        before=$stock
        after=$next
        ;;
    restore)
        if [ "$staged" = yes ]; then rm "$stage"; sync -f .; fi
        [ "$current" = ubuntu ] || exit 0
        before=$next
        after=$stock
        ;;
esac
(set -C; cat "$after" > "$stage")
sync -f "$stage"
cmp -s "$after" "$stage" || fail '暂存文件未能读回。'
cmp -s "$before" "$theme" || fail '原主题已变化，停止替换。'
mv -T "$stage" "$theme"
sync -f .
cmp -s "$after" "$theme" || fail '新主题未能读回。'
