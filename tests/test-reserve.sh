#!/usr/bin/env bash
# 项目：PianoSwitch
# 文件：test-reserve.sh
# 作者：Codex
# 日期：2026-12-28
# 在独立回环卷上验证正式预留工具，不接受设备路径。
set -euo pipefail
umask 077
[[ $EUID == 0 && ( $# == 0 || ( $# == 1 && $1 == --fragmented ) ) ]]
mode=${1:-normal}
tool=$(realpath -e "$(dirname "$0")/../private/reserve-android")
bin=$(dirname "$tool")
[[ ! -e /dev/mapper/piano-hyperos && -x $bin/loop-map && -x $bin/resolve ]]
[[ $(findmnt -no FSTYPE -T /run) == tmpfs ]]
(( $(df -B1 --output=avail /var/tmp | tail -1) > 60*1024**3 ))
work=$(mktemp -d /var/tmp/piano-reserve.XXXXXXXX)
keys=$(mktemp -d /run/piano-reserve.XXXXXXXX)
name=piano-${work##*.}
opened=0
mapped=0
loop=
cd "$work"
cleanup() {
    trap - EXIT
    cd "$work"
    if (( opened )); then cryptsetup close piano-hyperos || exit 1; fi
    if (( mapped )); then dmsetup remove "$name" || exit 1; fi
    if [[ -n $loop ]]; then losetup -d "$loop" || exit 1; fi
    if mountpoint -q fs; then umount fs || exit 1; fi
    cd /
    rm -r -- "$keys" "$work"
}
trap cleanup EXIT
mkdir fs
truncate -s 44G lab.img
mkfs.f2fs -q -O encrypt lab.img
mount -t f2fs -o loop,nodev,nosuid,noexec lab.img fs
(cd fs && "$bin/test-fscrypt")
(
    cd fs/encrypted
    "$tool" policy
    rc=0
    "$tool" reserve 2>"$work/refusal" || rc=$?
    [[ $rc == 2 && ! -e hyperos.img ]]
    grep -F '新文件继承了文件级加密' "$work/refusal"
)
mkdir -m700 fs/storage
cd fs/storage
if [[ $mode == --fragmented ]]; then
    # 在同一实验卷中交错分配两个固定文件，让范围查询跨越256条边界。
    touch hyperos.img spacer
    f2fs_io pinfile set hyperos.img
    f2fs_io pinfile set spacer
    for ((i=0; i<512; i++)); do
        fallocate -o "$((i*32))MiB" -l 32MiB hyperos.img
        fallocate -o "$((i*2))MiB" -l 2MiB spacer
    done
    sync -f hyperos.img
    "$tool" inspect
else
    "$tool" reserve
fi
rc=0
"$tool" reserve || rc=$?
[[ $rc == 2 ]]
head -c 64 /dev/urandom > "$keys/pass"
cryptsetup luksFormat --batch-mode --type luks2 --key-file "$keys/pass" --pbkdf argon2id \
    --pbkdf-memory 65536 --iter-time 500 hyperos.img
outer=$(cryptsetup luksUUID hyperos.img)
cryptsetup open --key-file "$keys/pass" hyperos.img piano-hyperos
opened=1
mkswap --quiet --label hyperos /dev/mapper/piano-hyperos
inner=$(blkid -p -s UUID -o value /dev/mapper/piano-hyperos)
if [[ $mode == --fragmented ]]; then
    # 只写入本次新建、尚未激活的临时交换区，避开卷头。
    dd if=/dev/urandom of="$keys/samples" bs=4096 count=511 status=none
    for ((i=0; i<511; i++)); do
        dd if="$keys/samples" of=/dev/mapper/piano-hyperos bs=4096 skip="$i" \
            seek="$((i*8192+6144))" count=1 conv=notrunc status=none
    done
fi
cryptsetup close piano-hyperos
opened=0
sync -f hyperos.img
"$bin/loop-map" inspect | jq -cs --arg outer "$outer" --arg inner "$inner" \
    '{os:"hyperos",outer:$outer,inner:$inner,ranges:.}' > "$keys/map"
if [[ $mode == --fragmented ]]; then jq -e '.ranges | length > 256' "$keys/map" >/dev/null; fi
openssl genpkey -algorithm ED25519 -out "$keys/secret"
openssl pkey -in "$keys/secret" -pubout -out "$keys/pub"
openssl pkeyutl -sign -rawin -inkey "$keys/secret" -in "$keys/map" -out "$keys/sig"
rm "$keys/secret"
filefrag -v hyperos.img > "$work/before"
cd "$work"
umount fs
mount -t f2fs -o loop,ro,nodev,nosuid,noexec lab.img fs
cd fs/storage
"$tool" inspect
filefrag -v hyperos.img > "$work/after"
cmp "$work/before" "$work/after"
echo '16GiB文件预留、拒绝覆盖、卸载重挂和范围核对通过。'
cd "$work"
umount fs
loop=$(losetup --find --show --read-only --sector-size 4096 lab.img)
[[ $loop =~ ^/dev/loop[0-9]+$ && $(blockdev --getro "$loop") == 1 ]]
openssl pkeyutl -verify -pubin -inkey "$keys/pub" -rawin -in "$keys/map" -sigfile "$keys/sig"
jq -e --arg outer "$outer" --arg inner "$inner" --argjson end "$(blockdev --getsz "$loop")" \
    '.os=="hyperos" and .outer==$outer and .inner==$inner and
     (reduce .ranges[] as $r (0; if ($r[0]==. and $r[1]>0 and $r[2]>0 and
      $r[1]+$r[2]<=$end) then .+$r[1] else error("invalid range") end))==33554432' "$keys/map" >/dev/null
jq -r --arg dev "$loop" '.ranges[]|[.[0],.[1],"linear",$dev,.[2]]|join(" ")' "$keys/map" > "$keys/table"
dmsetup create "$name" --readonly < "$keys/table"
mapped=1
backing=/dev/mapper/$name
[[ $(cryptsetup luksUUID "$backing") == "$outer" ]]
cat "$keys/pass" | "$bin/unlock" hyperos "$outer" "$backing"
opened=1
udevadm settle --timeout=10
[[ $(blockdev --getro /dev/mapper/piano-hyperos) == 1 ]]
"$bin/probe-test" "$bin/resolve" hyperos "$outer" "$inner" /dev/mapper/piano-hyperos
if [[ $mode == --fragmented ]]; then
    for ((i=0; i<511; i++)); do
        dd if=/dev/mapper/piano-hyperos bs=4096 skip="$((i*8192+6144))" count=1 status=none
    done > "$keys/readback"
    cmp "$keys/samples" "$keys/readback"
    echo '重建后511处加密样本读回一致。'
fi
echo '已在F2FS完全卸载时从签名范围重建只读卷，解锁并核对交换区身份。'
