#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 test-arm64-sleep.sh
# 作者 Codex
# 日期 2026-12-30
# 用两套临时LUKS2卷和独立的ARM64启动验证交替休眠。
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 1 && $(uname -m) == aarch64 ]]
kernel=$(realpath -e "$1")
[[ -f $kernel && -r $kernel ]]
base=$(dirname "$(realpath -e "$0")")
[[ $(findmnt -nro FSTYPE -T /dev/shm) == tmpfs ]]
work=$(mktemp -d /dev/shm/piano-sleep.XXXXXXXX)
trap 'rm -r -- "$work"' EXIT
cd "$work"
mkdir -p root/{bin,dev,mnt,proc,sys,run,tmp,usr/bin}
install -m 0755 "$base/arm64-sleep-init.sh" root/init
install -m 0755 /bin/busybox root/bin/
ln -s busybox root/bin/sh
make -s -C "$base/.." BIN="$work" "$work/unlock" "$work/resolve" "$work/loop-map"
install -m 0755 resolve root/usr/bin/
/usr/lib/dracut/dracut-install -D "$work/root" -l "$work/unlock" /usr/bin/unlock
for tool in mkswap sqlite3 dmsetup; do
    /usr/lib/dracut/dracut-install -D "$work/root" -l "$(command -v "$tool")" "/usr/bin/$tool"
done
for mod in libmd5 dm-mod dm-crypt; do
    install -m 0644 "$(modinfo -n "$mod")" "root/$mod.ko"
done
archive() {
    (cd root && find . -print0 | cpio --null --quiet -o -H newc --owner=0:0) >"$1.cpio"
}
boot() {
    local slot=$1 mode=$2 log=$1-$2.log
    shift 2
    echo "启动 $slot $mode"
    qemu-system-aarch64 -M virt,gic-version=3 -cpu max -m 512M -smp 1 \
        -nodefaults -no-reboot -display none -serial stdio -nic none \
        -kernel "$kernel" -initrd "$slot.cpio" -append "console=ttyAMA0 panic=-1 quiet -- $mode" \
        -device virtio-rng-device -drive if=none,id=swap,file=ext4.img,format=raw \
        -device virtio-blk-device,drive=swap,serial=piano-sleep-lab,logical_block_size=4096,physical_block_size=4096 "$@" |
        tr -d '\r' >"$log" || { tail -30 "$log" >&2; exit 1; }
    if ! grep -q '^PIANO-' "$log" || grep -q 'Kernel panic' "$log"; then
        tail -30 "$log" >&2
        exit 1
    fi
}
# loop-map的ext4实验模式只接受完整分配的256MiB文件。
truncate -s 768M ext4.img
mkfs.ext4 -q -b 4096 ext4.img
for slot in ubuntu hyperos; do
    head -c 64 /dev/urandom >"$slot.key"
    truncate -s 256M "$slot.img"
    cryptsetup luksFormat --batch-mode --type luks2 --sector-size 4096 --pbkdf-memory 65536 \
        --key-file "$slot.key" "$slot.img"
done
install -m 0755 loop-map root/
archive setup
boot setup prepare \
    -drive if=none,id=a,file=ubuntu.img,format=raw,readonly=on \
    -device virtio-blk-device,drive=a,serial=source-ubuntu \
    -drive if=none,id=b,file=hyperos.img,format=raw,readonly=on \
    -device virtio-blk-device,drive=b,serial=source-hyperos \
    -device virtio-serial-device \
    -chardev file,id=one,path=ubuntu.json -device virtserialport,chardev=one,nr=1,name=one \
    -chardev file,id=two,path=hyperos.json -device virtserialport,chardev=two,nr=2,name=two
grep -Fxq PIANO-PREPARED setup-prepare.log
rm root/loop-map
# 只接受完整、互不重叠、位于这份临时镜像内的范围。
# 普通文件走同一块虚拟磁盘，休眠文件的范围在文件系统映射中拒绝读写。
jq -sr --argjson end "$(( $(stat -c %s ext4.img) / 512 ))" '
    def linear($start;$stop):
        if $start < $stop then [$start,$stop-$start,"linear","/dev/vda",$start] else empty end;
    (reduce (sort_by(.[2])[]) as $r ({pos:0,rows:[]};
        if $r[2]<.pos or $r[1]<=0 or $r[2]+$r[1]>$end then error("invalid physical range") end |
        .rows += [linear(.pos;$r[2]), [$r[2],$r[1],"error"]] |
        .pos = $r[2]+$r[1])) |
    (.rows[],linear(.pos;$end)) | join(" ")' ubuntu.json hyperos.json >root/protected
for slot in ubuntu hyperos; do
    jq -se '(reduce .[] as $r (0; if $r[0]==. then .+$r[1]
        else error("invalid logical range") end))==524288' "$slot.json" >/dev/null
    jq -r '[.[0],.[1],"linear","/dev/vda",.[2]]|join(" ")' "$slot.json" >root/mapping
    install -m 0600 "$slot.key" root/session.key
    echo "$slot" >root/slot
    cryptsetup luksUUID "$slot.img" >root/luks.uuid
    uuidgen >root/swap.uuid
    archive "$slot"
done
declare -A token
for slot in ubuntu hyperos; do
    boot "$slot" save
    token[$slot]=$(grep -Ex 'PIANO-BEFORE [A-F0-9]{32}' "$slot-save.log")
    if grep -q 'PIANO-AFTER' "$slot-save.log"; then exit 1; fi
done
[[ ${token[ubuntu]} != "${token[hyperos]}" ]]
for slot in ubuntu hyperos; do
    boot "$slot" resume
    grep -Fxq PIANO-RESUME "$slot-resume.log"
    if grep -q 'PIANO-BEFORE' "$slot-resume.log"; then exit 1; fi
    grep -Fxq "${token[$slot]/BEFORE/AFTER}" "$slot-resume.log"
    grep -Fxq PIANO-DONE "$slot-resume.log"
done
grep -Fxq PIANO-FILE ubuntu-resume.log
e2fsck -fn ext4.img
echo '两个独立的ARM64会话均从加密交换区恢复并完成原内存事务。'
