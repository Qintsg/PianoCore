#!/usr/bin/env bash
# 项目：PianoSwitch
# 文件：test-pin.sh
# 作者：Codex
# 日期：2026-12-28
# 在临时F2FS卷验证固定文件、卸载重挂和读回，禁止传入外部设备。
set -euo pipefail
umask 077
export LC_ALL=C
[[ $EUID == 0 && $# == 0 ]]
[[ $(findmnt -no FSTYPE -T /run) == tmpfs ]]
work=$(mktemp -d /run/piano-pin.XXXXXXXX)
cd "$work"
cleanup() {
    trap - EXIT
    if mountpoint -q volume; then umount volume || exit 1; fi
    cd /
    rm -r -- "$work"
}
trap cleanup EXIT
mkdir volume
truncate -s 768M volume.img
mkfs.f2fs -q volume.img
mount -t f2fs -o loop,nodev,nosuid,noexec volume.img volume
file=volume/pinned
touch "$file"
f2fs_io pinfile set "$file"
fallocate -l 128M "$file"
dd if=/dev/urandom of=sample bs=1M count=1 status=none
for pos in 0 63 127; do
    dd if=sample of="$file" bs=1M seek="$pos" conv=notrunc,fsync status=none
done
inspect() {
    f2fs_io pinfile get "$file"
    lsattr -d "$file" | grep -q '^[^ ]*C'
    for pos in 0 63 127; do
        dd if="$file" bs=1M skip="$pos" count=1 status=none | cmp sample -
    done
}
inspect
filefrag -v "$file" > before
umount volume
mount -t f2fs -o loop,ro,nodev,nosuid,noexec volume.img volume
inspect
filefrag -v "$file" > after
cmp before after
echo 'F2FS重挂后固定标记、文件范围和首中尾数据均一致。'
