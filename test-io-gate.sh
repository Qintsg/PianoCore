#!/usr/bin/env bash
# 项目 PianoSwitch
# 文件 test-io-gate.sh
# 作者 Codex
# 日期 2026-12-28
# 仅在内存文件系统的临时LUKS2卷上检查排队、新请求和授权失败后的隔离。
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID == 0 && $# == 0 && $(findmnt -no FSTYPE -T /run) == tmpfs ]]
(( $(df -B1 --output=avail /run | tail -1) > 256*1024**2 ))
work=$(mktemp -d /run/piano-io.XXXXXXXX)
cd "$work"
crypt=piano-crypt-${work##*.}
gate=piano-gate-${work##*.}
source=/dev/mapper/$crypt
dev=/dev/mapper/$gate
opened=0
mapped=0
paused=0
loop=
reject_io() {
    dmsetup load "$gate" --table "0 $size error"
    dmsetup resume "$gate"
    paused=0
}
cleanup() {
    trap - EXIT
    if (( paused )); then reject_io; fi
    wait
    if (( mapped )); then dmsetup remove --retry "$gate"; fi
    if (( opened )); then cryptsetup close "$crypt"; fi
    if [[ -n $loop ]]; then losetup -d "$loop"; fi
    cd /
    rm -r -- "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
truncate -s 96M lab
loop=$(losetup --find --show lab)
[[ $loop =~ ^/dev/loop[0-9]+$ && $(losetup -n -O BACK-FILE "$loop") == "$work/lab" ]]
head -c 64 /dev/urandom > key
head -c 64 /dev/urandom > unrelated
cryptsetup luksFormat --batch-mode --type luks2 --key-file key --pbkdf argon2id \
    --pbkdf-memory 32768 --iter-time 350 "$loop"
cryptsetup open --key-file key "$loop" "$crypt"
opened=1
size=$(blockdev --getsz "$source")
(( size > 16384 ))
head -c 4096 /dev/urandom > original
head -c 4096 /dev/urandom > change
read_sample() {
    exec gnudd if="$1" iflag=direct bs=4096 count=1 skip=512 status=none
}
write_sample() {
    exec gnudd if="$1" of="$2" oflag=direct bs=4096 count=1 seek=1024 conv=nocreat,notrunc status=none
}
check_waiting() {
    local pid
    for pid in "$@"; do
        [[ $(ps -o stat= -p "$pid") == D* ]]
    done
}
check_write() {
    gnudd if="$source" iflag=direct bs=4096 count=1 skip=1024 status=none | cmp - "$1"
}
expect_eio() {
    local rc=0
    wait "$1" || rc=$?
    [[ $rc == 1 ]]
    grep -q 'Input/output error' "$2"
}
[[ -b $source ]]
gnudd if=original of="$source" bs=4096 seek=512 oflag=direct conv=nocreat,notrunc status=none
for mode in deny hold; do
    (write_sample original "$source")
    dmsetup create "$gate" --table "0 $size linear $source 0"
    mapped=1
    udevadm settle --timeout=10
    [[ -b $dev ]]
    read_sample "$dev" | cmp - original
    dmsetup suspend --nolockfs "$gate"
    paused=1
    [[ $(dmsetup info -c --noheadings -o attr "$gate") == *s* ]]
    read_sample "$dev" > result 2>read.err &
    reader=$!
    write_sample change "$dev" 2>write.err &
    writer=$!
    rc=0
    cryptsetup open --test-passphrase --key-file unrelated "$loop" 2>auth.err || rc=$?
    [[ $rc == 2 ]]
    check_waiting "$reader" "$writer"
    [[ ! -s result ]]
    check_write original
    if [[ $mode == deny ]]; then
        reject_io
        expect_eio "$reader" read.err
        expect_eio "$writer" write.err
        read_sample "$dev" > result 2>read.err &
        expect_eio "$!" read.err
        write_sample change "$dev" 2>write.err &
        expect_eio "$!" write.err
        [[ ! -s result ]]
        check_write original
        echo '错误口令被拒绝，排队和新增的读写都返回EIO，原数据保持不变。'
    else
        # 保持原映射不变，避免更换表时丢失内联加密能力。
        read_sample "$dev" > late 2>late.err &
        late_reader=$!
        write_sample change "$dev" 2>late-write.err &
        late_writer=$!
        cryptsetup open --test-passphrase --key-file key "$loop"
        check_waiting "$reader" "$writer" "$late_reader" "$late_writer"
        [[ ! -s result && ! -s late ]]
        check_write original
        dmsetup resume "$gate"
        paused=0
        wait "$reader"
        wait "$writer"
        wait "$late_reader"
        wait "$late_writer"
        cmp result original
        cmp late original
        check_write change
        echo '错误口令后保持暂停，已有及新增请求在有效口令通过、恢复原映射后完成。'
    fi
    udevadm settle --timeout=10
    dmsetup remove --retry "$gate"
    mapped=0
done
