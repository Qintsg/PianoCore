#!/usr/bin/env bash
# 项目：PianoSwitch
# 文件：test-volumes.sh
# 作者：Codex
# 日期：2026-12-28
# 创建两块临时加密卷，检查密钥隔离、交换签名与重开后的设备身份。
set -euo pipefail
umask 077
export LC_ALL=C
[[ $EUID == 0 && $# == 0 ]]
command -v cryptsetup
resolver=$(dirname "$0")/../private/resolve
[[ -x $resolver ]]
probe=$(dirname "$0")/../private/probe-test
[[ -x $probe ]]
unlock=$(dirname "$0")/../private/unlock
[[ -x $unlock && ! -e /dev/mapper/piano-ubuntu && ! -e /dev/mapper/piano-hyperos ]]
[[ $(findmnt -n -o FSTYPE -T /var/tmp) == ext4 ]]
[[ $(findmnt -n -o FSTYPE -T /run) == tmpfs ]]
(( $(df --output=avail -B1 /var/tmp | tail -1) > 40*1024**3 ))
images=$(mktemp -d /var/tmp/piano-images.XXXXXXXX)
keys=$(mktemp -d /run/piano-keys.XXXXXXXX)
declare -A active ids swaps loops
systems=(ubuntu hyperos)
cleanup() {
    trap - EXIT HUP INT TERM
    for os in "${systems[@]}"; do
        if [[ -n ${active[$os]:-} ]]; then cryptsetup close "${active[$os]}"; fi
        if [[ -n ${loops[$os]:-} ]]; then losetup --detach "${loops[$os]}"; fi
    done
    rm -r -- "$keys" "$images"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
open_volume() {
    local os=$1 name="piano-${images##*.}-$1"
    cryptsetup open --type luks2 --key-file "$keys/$os" "$images/$os" "$name"
    active[$os]=$name
    device=/dev/mapper/$name
    [[ -b $device && $(blockdev --getsize64 "$device") -gt 16106127360 ]]
    uuid=$(cat "/sys/class/block/$(basename "$(readlink -f "$device")")/dm/uuid")
    [[ $uuid == CRYPT-LUKS2-"${ids[$os]//-/}"-* ]]
}
for os in "${systems[@]}"; do
    head -c 64 /dev/urandom > "$keys/$os"
    fallocate -l 16GiB "$images/$os"
    cryptsetup luksFormat --batch-mode --type luks2 --key-file "$keys/$os" \
        --pbkdf argon2id --pbkdf-memory 65536 --iter-time 500 "$images/$os"
    ids[$os]=$(cryptsetup luksUUID "$images/$os")
    open_volume "$os"
    mkswap --quiet --label "$os" "$device"
    swaps[$os]=$(blkid -p -s UUID -o value "$device")
done
[[ ${ids[ubuntu]} != "${ids[hyperos]}" && ${swaps[ubuntu]} != "${swaps[hyperos]}" ]]
for os in "${systems[@]}"; do
    cryptsetup close "${active[$os]}"
    unset 'active[$os]'
done
for os in "${systems[@]}"; do
    other=ubuntu
    if [[ $os == ubuntu ]]; then other=hyperos; fi
    loops[$os]=$(losetup --find --show "$images/$os")
    backing=${loops[$os]}
    rc=0
    "$unlock" "$os" "${ids[$os]}" "$backing" < "$keys/$os" || rc=$?
    [[ $rc == 2 ]]
    rc=0
    cat "$keys/$os" | "$unlock" "$os" "${ids[$os]}" "$images/$os" || rc=$?
    [[ $rc == 2 ]]
    rc=0
    head -c 65 /dev/urandom | "$unlock" "$os" "${ids[$os]}" "$backing" || rc=$?
    [[ $rc == 4 ]]
    rc=0
    cat "$keys/$os" | "$unlock" "$os" "${ids[$other]}" "$backing" || rc=$?
    [[ $rc == 3 ]]
    rc=0
    head -c 63 "$keys/$os" | "$unlock" "$os" "${ids[$os]}" "$backing" || rc=$?
    [[ $rc == 4 ]]
    rc=0
    cat "$keys/$other" | "$unlock" "$os" "${ids[$os]}" "$backing" || rc=$?
    [[ $rc == 5 && ! -e /dev/mapper/piano-$os ]]
    cat "$keys/$os" | "$unlock" "$os" "${ids[$os]}" "$backing"
    active[$os]=piano-$os
    device=/dev/mapper/piano-$os
    udevadm settle --timeout=10
    [[ $(blkid -p -s TYPE -o value "$device") == swap ]]
    [[ $(blkid -p -s UUID -o value "$device") == "${swaps[$os]}" ]]
    [[ $(blkid -p -s LABEL -o value "$device") == "$os" ]]
    [[ $("$resolver" "$os" "${ids[$os]}" "${swaps[$os]}" "$device") == cold ]]
    "$probe" "$resolver" "$os" "${ids[$os]}" "${swaps[$os]}" "$device"
    for bad in "$other ${ids[$os]} ${swaps[$os]}" "$os ${ids[$other]} ${swaps[$os]}" "$os ${ids[$os]} ${swaps[$other]}"; do
        read -r system outer inner <<< "$bad"
        rc=0
        "$probe" "$resolver" "$system" "$outer" "$inner" "$device" || rc=$?
        [[ $rc == 2 ]]
    done
    echo "$os 密钥隔离、设备身份和交换区重开检查通过"
done
