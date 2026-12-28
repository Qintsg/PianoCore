#!/usr/bin/env bash
# 项目 PianoSwitch
# 文件 test-cold.sh
# 作者 Codex
# 日期 2026-12-28
# 在实机ESP的内存副本上验证安装包的BusyBox写入、跨挂载读回和两端撤销。
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 1 && -f $1 && ! -L $1 ]]
busybox_bin=$(command -v "${BUSYBOX:-busybox}")
[[ $busybox_bin == /* && -x $busybox_bin ]]
base=$(cd "$(dirname "$0")/.." && pwd -P)
[[ $(stat -c %s "$1") == 536870912 ]]
[[ $(findmnt -n -o FSTYPE -T /dev/shm) == tmpfs ]]
work=$(mktemp -d /dev/shm/piano-cold.XXXXXXXX)
esp=$work/esp
img=$work/loop.img
loop=
cleanup() {
    if mountpoint -q "$esp"; then sudo -n umount "$esp" || exit 1; fi
    if [[ -n $loop ]]; then sudo -n losetup --detach "$loop" || exit 1; fi
    rm -r -- "$work"
}
trap cleanup EXIT
mkdir "$esp" "$work/pkg"
cp -- "$1" "$img"
chmod 0600 "$img"
loop=$(sudo -n losetup --find --show "$img")
[[ $loop =~ ^/dev/loop[0-9]+$ ]]
[[ $(losetup --noheadings --output BACK-FILE "$loop") == "$img" ]]
unzip -q "$base/private/PianoSwitch-Cold-1.1.zip" -d "$work/pkg"
cd "$work/pkg"
cmp cold-theme.sh "$base/runtime/cold-theme.sh"
cmp cold-esp.sh "$base/runtime/cold-esp.sh"
for file in "$base"/android/cold/*; do cmp "$file" "$(basename "$file")"; done
for name in stock-theme.conf ubuntu-theme.conf profile.sha256; do
    cmp "$name" "$base/private/cold/$name"
done
mount_lab() {
    sudo -n mount -t vfat -o "$1,uid=$UID,umask=077,nosuid,nodev,noexec" "$loop" "$esp"
    [[ $(findmnt -nro SOURCE --mountpoint "$esp") == "$loop" ]]
    [[ ,$(findmnt -nro VFS-OPTIONS --mountpoint "$esp"), == *",$1,"* ]]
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
theme=$esp/EFI/visor/themes/twilight.conf
temp=$esp/EFI/visor/themes/piano.tmp
[[ $(android status) == original ]]
cp "$theme" "$work/original"
cp "$esp/EFI/visor/boot.conf" "$work/menu"
for restore in linux_theme android; do
    android choose-ubuntu
    sudo -n umount "$esp"
    mount_lab ro
    [[ $(linux_theme status) == ubuntu ]]
    cmp ubuntu-theme.conf "$theme"
    sudo -n umount "$esp"
    mount_lab rw
    expect_refusal android choose-ubuntu
    "$restore" restore
    [[ $(android status) == original ]]
    cmp "$theme" "$work/original"
    echo "$restore 已撤销选择，原主题逐字节恢复。"
done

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
# AndroidBoot缺失时不可登记。
mv "$esp/EFI/tools/AndroidBoot.efi" "$work/AndroidBoot.efi"
expect_refusal android choose-ubuntu
mv "$work/AndroidBoot.efi" "$esp/EFI/tools/AndroidBoot.efi"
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
sudo -n umount "$esp"
sudo -n losetup --detach "$loop"
loop=
fsck.fat -n "$img"
echo '已验证重挂载、两端撤销、中断、冲突和引导变动拒绝。'
