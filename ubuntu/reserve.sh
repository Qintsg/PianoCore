#!/usr/bin/env bash
# 项目：PianoSwitch
# 文件：reserve.sh
# 作者：Codex
# 日期：2026-12-28
# 在本机ext4根目录所在分区预留两个文件，禁止覆盖、激活或输出物理地址。
set -euo pipefail
umask 077
export LC_ALL=C
[[ $EUID == 0 && $# == 0 ]]
[[ $(tr -d '\000' </proc/device-tree/model) == 'Xiaomi Pad 8 Pro' ]]
base=/var/lib/piano
dest=$base/hibernate
[[ $(realpath -e "$base") == "$base" && $(stat -c %u:%a "$base") == 0:755 ]]
[[ $(findmnt -n -o TARGET,FSTYPE -T "$base" --raw) == '/ ext4' ]]
[[ $(findmnt -n -o SOURCE -T "$base") == "$(realpath -e /dev/disk/by-partlabel/sunuefi_root)" ]]
[[ ! -e $dest && ! -L $dest ]] || { echo '预留目录已存在，拒绝覆盖。'; exit 2; }
size=$((16*1024**3))
(( $(df --output=avail -B1 "$base" | tail -1) > 2*size + 32*1024**3 ))
work=$(mktemp -d "$base/.reserve.XXXXXXXX")
trap 'if [[ -d $work ]]; then rm -r -- "$work"; fi' EXIT
for os in ubuntu hyperos; do
    file=$work/$os.img
    fallocate -l "$size" "$file"
    sync -f "$file"
    [[ $(stat -c %u:%a:%h:%s "$file") == "0:600:1:$size" ]]
    (( $(stat -c %b "$file") * 512 >= size ))
    filefrag "$file"
done
mv -T -n "$work" "$dest"
[[ ! -d $work ]]
sync -f "$dest"
du -B1 "$dest"/*.img
