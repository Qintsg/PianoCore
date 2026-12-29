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
case "$1" in
    inspect|status|choose-ubuntu|choose-hyperos|cancel-ubuntu|cancel-hyperos|restore) ;;
    *) exit 2 ;;
esac
grep -Fq " $esp vfat " /proc/self/mounts || exit 3
cd "$esp"

fail() {
    echo "$1" >&2
    exit 3
}
theme=EFI/visor/themes/twilight.conf
stage=EFI/visor/themes/piano.tmp
stock=$base/stock-theme.conf
for name in stock ubuntu hyperos legacy v13-ubuntu v13-hyperos; do
    [ -s "$base/$name-theme.conf" ] || fail '缺少本机切换配置。'
done
[ -s "$base/profile.sha256" ] || exit 3
identify() {
    [ -f "$1" ] || return 1
    for key in stock ubuntu hyperos legacy v13-ubuntu v13-hyperos; do
        if cmp -s "$base/$key-theme.conf" "$1"; then
            if [ "$key" = stock ]; then echo original; else echo "$key"; fi
            return 0
        fi
    done
    return 1
}
current=$(identify "$theme") || fail '主题缺失或已被修改，保留现场。'
staged=no
if [ -e "$stage" ]; then
    staged=$(identify "$stage") || fail '暂存内容未知，保留现场。'
fi

# 恢复只撤销自己的精确内容，允许在升级导致其他文件变动后撤销。
if [ "$1" = status ] || [ "$1" = choose-ubuntu ] || [ "$1" = choose-hyperos ]; then
    # 只核对这四个固定路径，缺行、多行或名称不同的清单不能通过。
    records=$(sha256sum EFI/BOOT/BOOTAA64.EFI EFI/tools/AndroidBoot.efi \
        EFI/tools/PianoGunyah.efi EFI/visor/boot.conf) || fail '无法读取引导文件。'
    printf '%s\n' "$records" | cmp -s - "$base/profile.sha256" ||
        fail '引导文件已变化，请重新核对本机启动配置。'
    for item in EFI/piano/Image EFI/piano/initrd.img EFI/piano/piano.dtb; do
        [ -s "$item" ] && [ -f "$item" ] || fail "缺少Ubuntu引导文件 $item。"
    done
    for item in EFI/visor/next-os.once EFI/visor/next-os.new EFI/visor/next-os.lock EFI/visor/oneshot; do
        [ ! -e "$item" ] || fail '已有其他启动请求。'
    done
fi
case "$1" in
    inspect|status)
        if [ "$staged" != no ]; then echo staged; else echo "$current"; fi
        exit 0
        ;;
    choose-ubuntu|choose-hyperos)
        [ "$current" = original ] && [ "$staged" = no ] || fail '已经有选择或暂存文件。'
        before=$stock
        after=$base/${1#choose-}-theme.conf
        ;;
    restore|cancel-ubuntu|cancel-hyperos)
        if [ "$1" != restore ]; then
            target=${1#cancel-}
            [ "$current" = original ] || [ "$current" = "$target" ] || fail '其他系统的选择不能撤销。'
            [ "$staged" = no ] || [ "$staged" = "$target" ] || fail '已有其他暂存请求。'
        fi
        if [ "$staged" != no ]; then rm "$stage"; sync -f .; fi
        [ "$current" != original ] || exit 0
        before=$base/$current-theme.conf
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
