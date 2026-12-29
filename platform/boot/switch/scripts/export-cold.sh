#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 export-cold.sh
# 作者 Codex
# 日期 2026-12-28
# 在piano的rescue卷上新增已打包的切换模块，保留既有文件和Android安全标签。
set -euo pipefail
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
[[ $EUID == 0 && $# -ge 1 ]]
base=$(cd "$(dirname "$0")/.." && pwd -P)
name=PianoSwitch-Cold-1.3.1.zip
src=$base/private/$name
[[ -s $src && -f $src && ! -L $src ]]
unzip -p "$src" module.prop | cmp - "$base/android/cold/module.prop"
command -v getfattr >/dev/null
work=$(mktemp -d /run/piano-export.XXXXXXXX)
dir=$work/volume
mkdir "$dir"
loop=
cleanup() {
    if mountpoint -q "$dir"; then umount "$dir" || exit 1; fi
    if [[ -n $loop ]]; then losetup --detach "$loop" || exit 1; fi
    rmdir "$dir"
    if [[ -f $work/test.img ]]; then rm "$work/test.img"; fi
    rmdir "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

case "$1" in
    --test)
        [[ $# == 2 && -f $2 && ! -L $2 && $(stat -c %s "$2") == 134217728 ]]
        # 同一个可写回环设备贯穿三次挂载，避免复用尚未释放的只读设备。
        cp --sparse=always -- "$2" "$work/test.img"
        chmod 0600 "$work/test.img"
        loop=$(losetup --find --show "$work/test.img")
        [[ $(losetup --noheadings --output BACK-FILE "$loop") == "$work/test.img" ]]
        dev=$loop
        ;;
    --rescue)
        [[ $# == 1 && $(findmnt -nro SOURCE /) == /dev/sda36 ]]
        tr '\000' '\n' < /sys/firmware/devicetree/base/compatible | grep -Fxq xiaomi,piano
        dev=$(realpath -e /dev/disk/by-partlabel/rescue)
        [[ $dev == /dev/sda32 && -b $dev && $(blockdev --getsize64 "$dev") == 134217728 ]]
        grep -Fxq PARTNAME=rescue /sys/class/block/sda32/uevent
        holders=$(ls -A /sys/class/block/sda32/holders)
        [[ -z $holders && $(cat /sys/power/resume) == 0:0 ]]
        for table in /proc/self/mountinfo /proc/1/mountinfo; do
            awk -v n="$(cat /sys/class/block/sda32/dev)" '$3==n{busy=1} END{exit (!NR || busy)}' "$table"
        done
        ;;
    *) exit 2 ;;
esac
[[ $(blkid -s TYPE -o value "$dev") == ext4 ]]
tune2fs -l "$dev" | grep -E '^Filesystem state: +clean$'
ref=$dir/PianoSwitch-Cold-1.0.zip
target=$dir/$name
tmp=$dir/.$name.pending
label() {
    getfattr --absolute-names --only-values -n security.selinux "$1" | tr -d '\000'
}
check_destination() {
    [[ -f $ref && ! -L $ref && $(stat -c %u:%g:%a "$ref") == 0:0:600 ]]
    [[ $(label "$ref") == u:object_r:cache_file:s0 ]]
    [[ ! -e $target && ! -L $target && ! -e $tmp && ! -L $tmp ]]
    [[ ! -e $dir/Piano-192.pending && ! -e $dir/Piano-192.verified ]]
}
mount_volume() {
    local mode=$1
    local flags=nodev,nosuid,noexec
    case "$mode" in
        ro) flags+=,ro,noload ;;
        rw) flags+=,rw ;;
        *) exit 2 ;;
    esac
    mount -t ext4 -o "$flags" "$dev" "$dir"
    [[ $(findmnt -nro SOURCE --mountpoint "$dir") == "$dev" ]]
    [[ ,$(findmnt -nro VFS-OPTIONS --mountpoint "$dir"), == *",$mode,"* ]]
}
mount_volume ro
check_destination
umount "$dir"
mount_volume rw
check_destination
cp --attributes-only --preserve=mode,ownership,xattr -- "$ref" "$tmp"
cat "$src" > "$tmp"
sync -f "$tmp"
[[ $(stat -c %u:%g:%a "$tmp") == 0:0:600 && $(label "$tmp") == u:object_r:cache_file:s0 ]]
cmp "$src" "$tmp"
mv -nT "$tmp" "$target"
[[ ! -e $tmp ]]
sync -f "$dir"
umount "$dir"
mount_volume ro
cmp "$src" "$target"
[[ $(label "$target") == u:object_r:cache_file:s0 ]]
umount "$dir"
e2fsck -fn "$dev" | tail -1
echo "已在$1模式验证 $name。"
