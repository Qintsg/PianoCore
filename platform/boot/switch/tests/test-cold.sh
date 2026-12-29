#!/usr/bin/env bash
# 项目 PianoSwitch
# 文件 test-cold.sh
# 作者 Codex
# 日期 2026-12-28
# 在实机ESP的内存副本上验证安装包的BusyBox写入、跨挂载读回和两端撤销。
set -euo pipefail
umask 077
[[ $EUID != 0 ]]
# GNOME会抢先挂载新出现的回环设备，测试进程退出时自动恢复桌面行为。
if [[ $# == 1 && :${XDG_CURRENT_DESKTOP:-}: == *:GNOME:* ]]; then
    exec gnome-session-inhibit --inhibit=automount --reason='验证Visor内存副本' bash "$0" --inhibited "$1"
fi
if [[ $# == 2 && $1 == --inhibited ]]; then shift; fi
[[ $# == 1 && -f $1 && ! -L $1 ]]
busybox_bin=$(command -v "${BUSYBOX:-busybox}")
[[ $busybox_bin == /* && -x $busybox_bin ]]
base=$(cd "$(dirname "$0")/.." && pwd -P)
[[ $(stat -c %s "$1") == 536870912 ]]
[[ $(findmnt -n -o FSTYPE -T /dev/shm) == tmpfs ]]
work=$(mktemp -d /dev/shm/piano-cold.XXXXXXXX)
img=$work/loop.img
lookup_loop() {
    loop=$(losetup -n -O NAME -j "$img")
}
check_loop() {
    [[ $loop =~ ^/dev/loop[0-9]+$ ]]
    [[ $(cat "/sys/class/block/${loop##*/}/loop/backing_file") == "$img" ]]
}
unmount_lab() {
    check_loop
    udisksctl unmount --no-user-interaction -b "$loop" >/dev/null
}
detach_lab() {
    check_loop
    udisksctl loop-delete --no-user-interaction -b "$loop"
    lookup_loop
    [[ -z $loop ]]
}
cleanup() {
    if [[ -e $img ]]; then
        lookup_loop
        if [[ -n $loop ]]; then
            check_loop
            if findmnt -n -S "$loop" >/dev/null; then
                unmount_lab
                lookup_loop
            fi
            if [[ -n $loop ]]; then detach_lab; fi
        fi
    fi
    rm -r -- "$work"
}
trap cleanup EXIT
mkdir "$work/pkg"
cp -- "$1" "$img"
chmod 0600 "$img"
udisksctl loop-setup --no-user-interaction --no-partition-scan -f "$img" >/dev/null
lookup_loop
check_loop
unzip -q "$base/private/PianoSwitch-Cold-1.3.1.zip" -d "$work/pkg"
cd "$work/pkg"
cmp cold-theme.sh "$base/runtime/cold-theme.sh"
cmp cold-esp.sh "$base/runtime/cold-esp.sh"
for file in "$base"/android/cold/*; do cmp "$file" "$(basename "$file")"; done
for name in stock-theme.conf ubuntu-theme.conf hyperos-theme.conf legacy-theme.conf v13-{ubuntu,hyperos}-theme.conf profile.sha256; do
    cmp "$name" "$base/private/cold-1.3.1/$name"
done
mount_lab() {
    check_loop
    udisksctl mount --no-user-interaction -t vfat -o "$1,noexec,umask=077" -b "$loop" >/dev/null
    esp=$(findmnt -nro TARGET -t vfat -S "$loop")
    [[ $(stat -c '%u:%a' "$esp") == "$UID:700" ]]
    [[ $(findmnt -nro SOURCE --mountpoint "$esp") == "$loop" ]]
    [[ ,$(findmnt -nro VFS-OPTIONS --mountpoint "$esp"), == *",$1,"* ]]
    theme=$esp/EFI/visor/themes/twilight.conf
    temp=$esp/EFI/visor/themes/piano.tmp
}
android() {
    ASH_STANDALONE=1 "$busybox_bin" sh ./cold-theme.sh "$1" "$esp"
}
linux_theme() {
    /bin/sh ./cold-theme.sh "$1" "$esp"
}
expect_refusal() {
    local status=0
    "$@" || status=$?
    [[ $status == 3 ]]
}
mount_lab rw
[[ $(android status) == original ]]
cp "$theme" "$work/original"
cp "$esp/EFI/visor/boot.conf" "$work/menu"
# 缺少菜单记录时，即便已登记的三个程序均匹配，也必须停止。
cp profile.sha256 "$work/profile"
head -n 3 "$work/profile" > profile.sha256
expect_refusal linux_theme status
expect_refusal android choose-ubuntu
cmp "$theme" "$work/original"
cp "$work/profile" profile.sha256
for restore in linux_theme android; do
    android choose-ubuntu
    unmount_lab
    mount_lab ro
    [[ $(linux_theme status) == ubuntu ]]
    cmp ubuntu-theme.conf "$theme"
    unmount_lab
    mount_lab rw
    expect_refusal android choose-ubuntu
    "$restore" restore
    [[ $(android status) == original ]]
    cmp "$theme" "$work/original"
    echo "$restore 已撤销选择，原主题逐字节恢复。"
done

# Android端的服务还原新返回请求，旧的5秒选择仍可恢复。
for restore in android linux_theme; do
    linux_theme choose-hyperos
    unmount_lab
    mount_lab ro
    [[ $(android status) == hyperos ]]
    cmp hyperos-theme.conf "$theme"
    unmount_lab
    mount_lab rw
    expect_refusal linux_theme cancel-ubuntu
    "$restore" restore
    cmp "$theme" "$work/original"
    cp legacy-theme.conf "$theme"
    [[ $(android status) == legacy ]]
    expect_refusal "$restore" cancel-ubuntu
    "$restore" restore
    cmp "$theme" "$work/original"
done
for target in ubuntu hyperos; do
    grep -Fxq 'timeout=2' "$target-theme.conf"
    if [[ $target == ubuntu ]]; then title=Ubuntu; else title=HyperOS; fi
    grep -Fxq "default=$title" "$target-theme.conf"
    grep -Fxq "    name = \"$title\"" "$work/menu"
    cp "v13-$target-theme.conf" "$theme"
    [[ $(android status) == "v13-$target" ]]
    expect_refusal linux_theme "cancel-$target"
    linux_theme restore
    cmp "$theme" "$work/original"
    android "choose-$target"
    linux_theme "cancel-$target"
    cmp "$theme" "$work/original"
    cp "$target-theme.conf" "$temp"
    android "cancel-$target"
    [[ ! -e $temp && $(android status) == original ]]
done
cp hyperos-theme.conf "$temp"
expect_refusal linux_theme cancel-ubuntu
cmp "$temp" hyperos-theme.conf
android restore
cmp "$theme" "$work/original"

# 暂存落盘后中断，两侧都不再接受新选择，恢复时保留原主题。
cp ubuntu-theme.conf "$temp"
[[ $(linux_theme status) == staged ]]
expect_refusal android choose-ubuntu
linux_theme restore
[[ ! -e $temp ]]
cmp "$theme" "$work/original"
# 独立的Visor启动请求与冷切换必须互斥。
mkdir "$esp/EFI/visor/next-os.lock"
expect_refusal android choose-ubuntu
rmdir "$esp/EFI/visor/next-os.lock"
mkdir "$esp/EFI/visor/oneshot"
expect_refusal linux_theme choose-hyperos
expect_refusal android choose-ubuntu
rmdir "$esp/EFI/visor/oneshot"
# 无论哪种菜单，四个绑定文件缺少任意一个时都要阻止切换。
for item in BOOT/BOOTAA64.EFI tools/AndroidBoot.efi tools/PianoGunyah.efi visor/boot.conf; do
    mv "$esp/EFI/$item" "$work/absent"
    expect_refusal linux_theme status
    expect_refusal android choose-ubuntu
    expect_refusal linux_theme choose-hyperos
    mv "$work/absent" "$esp/EFI/$item"
done
# 任一Ubuntu引导文件缺失时拒绝选择，已有请求仍然可以还原。
for item in Image initrd.img piano.dtb; do
    android choose-ubuntu
    mv "$esp/EFI/piano/$item" "$work/$item"
    expect_refusal android status
    [[ $(linux_theme inspect) == ubuntu ]]
    linux_theme restore
    cmp "$theme" "$work/original"
    expect_refusal android choose-ubuntu
    mv "$work/$item" "$esp/EFI/piano/$item"
done
# 与本模块无关的同名文件不能被删除。
cp "$work/menu" "$temp"
expect_refusal android choose-ubuntu
expect_refusal linux_theme restore
cmp "$temp" "$work/menu"
rm "$temp"
# 保留设备上其他工具写入的未知主题。
cp "$work/menu" "$theme"
expect_refusal android choose-ubuntu
expect_refusal linux_theme restore
cmp "$theme" "$work/menu"
cp "$work/original" "$theme"
cmp "$work/menu" "$esp/EFI/visor/boot.conf"
[[ $(android status) == original ]]
unmount_lab
detach_lab
fsck.fat -n "$img"
echo '已验证重挂载、两端撤销、中断、冲突和引导变动拒绝。'
