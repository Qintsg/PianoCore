#!/usr/bin/env bash
# 项目：PianoSwitch
# 文件：test-handoff.sh
# 作者：Codex
# 日期：2026-12-28
# 仅在临时回环设备演练签名、只读重建、共享卷互斥和错误拒绝。
set -euo pipefail
umask 077
[[ $EUID == 0 && $# == 0 ]]
guard=$(realpath -e "$(dirname "$0")/../private/hold-share")
work=$(mktemp -d /run/piano-map.XXXXXXXX)
cd "$work"
name=piano-test-${work##*.}
mapped=0
loop=
cleanup() {
    trap - EXIT
    if mountpoint -q view; then umount view; fi
    if (( mapped )); then dmsetup remove "$name"; fi
    if [[ -n $loop ]]; then losetup -d "$loop"; fi
    cd /
    rm -r -- "$work"
}
trap cleanup EXIT
mkdir view
truncate -s 128M share
mkfs.exfat -s 4096 -L PIANOSHARE share >/dev/null
truncate -s 130M backing
dd if=share of=backing bs=1M seek=1 conv=notrunc status=none
loop=$(losetup --find --show --read-only --sector-size 4096 backing)
[[ $loop =~ ^/dev/loop[0-9]+$ ]]
id=$(blkid -p -o value -s UUID share)
boot=$(cat /proc/sys/kernel/random/boot_id)
epoch=$(date +%s)
openssl genpkey -algorithm ED25519 -out secret
openssl pkey -in secret -pubout -out public
jq -cn --arg id "$id" --arg boot "$boot" --argjson epoch "$epoch" \
    --argjson bytes "$(blockdev --getsize64 "$loop")" \
    '{purpose:"piano-lab",id:$id,boot:$boot,epoch:$epoch,bytes:$bytes,start:2048,length:262144}' > descriptor
openssl pkeyutl -sign -rawin -inkey secret -in descriptor -out signature
rm secret
verify() {
    openssl pkeyutl -verify -pubin -inkey public -rawin -in "$1" -sigfile signature >/dev/null || return 2
    jq -e --arg boot "$boot" --arg id "$id" --argjson epoch "$2" \
        --argjson size "$(blockdev --getsize64 "$loop")" \
        '.purpose=="piano-lab" and .id==$id and .boot==$boot and .epoch==$epoch and
         .bytes==$size and .start==2048 and .length==262144 and
         ((.start+.length)*512 <= .bytes)' "$1" >/dev/null || return 3
}
jq -c '.start=0' descriptor > changed
rc=0
verify changed "$epoch" || rc=$?
[[ $rc == 2 ]]
rc=0
verify descriptor "$((epoch+1))" || rc=$?
[[ $rc == 3 ]]
verify descriptor "$epoch"
table=$(jq -r --arg device "$loop" '"0 \(.length) linear \($device) \(.start)"' descriptor)
dmsetup create "$name" --readonly --table "$table"
mapped=1
dev=/dev/mapper/$name
[[ $(blockdev --getro "$dev") == 1 && $(blkid -p -o value -s UUID "$dev") == "$id" ]]
cmp share "$dev"
mount -t exfat -o ro,nosuid,nodev,noexec "$dev" view
rc=0
"$guard" "$dev" true || rc=$?
[[ $rc == 3 ]]
umount view
for shell in sh 'busybox ash'; do
    read -ra command <<< "$shell"
    # 子进程核对跨exec继承的描述符。
    # shellcheck disable=SC2016
    "$guard" "$dev" "${command[@]}" -c '[ "/proc/$$/fd/9" -ef "$1" ] || exit 2; if mount -t exfat -o ro,nosuid,nodev,noexec "$1" view; then exit 1; fi' sh "$dev"
done
mount -t exfat -o ro,nosuid,nodev,noexec "$dev" view
umount view
echo '签名校验、过期拒绝、4K回环只读映射、完整读回与共享卷互斥均通过。'
