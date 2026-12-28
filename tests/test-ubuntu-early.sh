#!/usr/bin/env bash
# 项目：PianoSwitch
# 文件：test-ubuntu-early.sh
# 作者：Codex
# 日期：2026-12-28
# 只在临时ext4回环卷上测试首次挂载前的只读解锁和密文完整性。
set -euo pipefail
umask 077
[[ $EUID == 0 && $# == 0 && ! -e /dev/mapper/piano-ubuntu ]]
bin=$(realpath -e "$(dirname "$0")/../private")
[[ $(findmnt -no FSTYPE -T /run) == tmpfs ]]
(( $(df -B1 --output=avail /run | tail -1) > 768*1024**2 ))
work=$(mktemp -d /run/piano-ext4.XXXXXXXX)
cd "$work"
name=ext4-${work##*.}
opened=0
mapped=0
loop=
cleanup() {
    trap - EXIT
    cd "$work"
    if (( opened )); then cryptsetup close piano-ubuntu || exit 1; fi
    if (( mapped )); then dmsetup remove "$name" || exit 1; fi
    if [[ -n $loop ]]; then losetup -d "$loop" || exit 1; fi
    if mountpoint -q fs; then umount fs || exit 1; fi
    cd /
    rm -r -- "$work"
}
trap cleanup EXIT
mkdir fs
truncate -s 512M lab
mkfs.ext4 -q -b 4096 lab
mount -t ext4 -o loop,nodev,nosuid,noexec lab fs
dd if=/dev/zero of=fs/ubuntu.img bs=1M count=256 conv=fsync status=none
head -c 64 /dev/urandom > pass
cryptsetup luksFormat --batch-mode --type luks2 --key-file pass --pbkdf argon2id \
    --pbkdf-memory 65536 --iter-time 500 fs/ubuntu.img
outer=$(cryptsetup luksUUID fs/ubuntu.img)
cryptsetup open --key-file pass fs/ubuntu.img piano-ubuntu
opened=1
vol=/dev/mapper/piano-ubuntu
mkswap --quiet --label ubuntu "$vol"
inner=$(blkid -p -s UUID -o value "$vol")
cryptsetup close piano-ubuntu
opened=0
sync -f fs/ubuntu.img
veritysetup format --root-hash-file=root fs/ubuntu.img tree >/dev/null
(cd fs && "$bin/loop-map" ext4-lab) | jq -cs '.' > ranges
umount fs
loop=$(losetup --find --show --sector-size 4096 --read-only lab)
[[ $loop =~ ^/dev/loop[0-9]+$ && $(blockdev --getro "$loop") == 1 ]]
jq -e --argjson end "$(blockdev --getsz "$loop")" \
    '(reduce .[] as $r (0; if ($r[0]==. and $r[1]>0 and $r[2]>0 and
      $r[2]+$r[1]<=$end) then .+$r[1] else error("invalid range") end))==524288' ranges >/dev/null
jq -r --arg dev "$loop" '.[]|[.[0],.[1],"linear",$dev,.[2]]|join(" ")' ranges > table
dmsetup create "$name" --readonly < table
mapped=1
dev=/dev/mapper/$name
[[ $(blockdev --getro "$dev") == 1 ]]
veritysetup verify --root-hash-file=root "$dev" tree
cat pass | "$bin/unlock" ubuntu "$outer" "$dev"
opened=1
udevadm settle --timeout=10
[[ $(blockdev --getro "$vol") == 1 ]]
"$bin/probe-test" "$bin/resolve" ubuntu "$outer" "$inner" "$vol"
cp tree damaged
dd if=/dev/urandom of=damaged bs=4096 seek=1 count=1 conv=notrunc status=none
if veritysetup verify --root-hash-file=root "$dev" damaged; then exit 1; fi
echo 'ext4未挂载时密文完整性验证、只读解锁、交换区识别和损坏拒绝均通过。'
