#!/bin/sh
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 arm64-sleep-init.sh
# 作者 Codex
# 日期 2026-12-30
# 仅供QEMU virt测试的PID 1。在首次挂载磁盘文件系统前恢复内存事务。
set -eu
[ "$$" = 1 ] || exit 1
export PATH=/usr/bin:/bin
busybox mount -t proc proc /proc
busybox mount -t sysfs sysfs /sys
busybox mount -t devtmpfs devtmpfs /dev
exec </dev/console >/dev/console 2>&1
busybox --install -s /bin
[ "$(tr -d '\000' </proc/device-tree/model)" = linux,dummy-virt ]
[ ! -e /dev/sda ]
if [ "$1" = prepare ]; then
    # 只在创建交换区之前挂载外层ext4。两个只读源卷按设备序列号识别。
    for dev in /sys/block/vd*; do
        case "$(cat "$dev/serial")" in
            piano-sleep-lab) disk=/dev/${dev##*/} ;;
            source-ubuntu) a=/dev/${dev##*/} ;;
            source-hyperos) b=/dev/${dev##*/} ;;
            *) exit 1 ;;
        esac
    done
    losetup /dev/loop0 "$disk"
    mount -t ext4 /dev/loop0 /mnt
    for slot in ubuntu hyperos; do
        case "$slot" in
            ubuntu) src=$a; port=/dev/vport0p1 ;;
            hyperos) src=$b; port=/dev/vport0p2 ;;
        esac
        [ -c "$port" ]
        mkdir "/mnt/$slot"
        cd "/mnt/$slot"
        dd if="$src" of=ubuntu.img bs=1M conv=fsync
        chattr +i ubuntu.img
        /loop-map ext4-lab >"$port"
    done
    cd /
    umount /mnt
    losetup -d /dev/loop0
    echo 'PIANO-PREPARED'
    poweroff -f
    exit 1
fi
[ "$(cat /sys/block/vda/serial)" = piano-sleep-lab ]
[ "$(cat /sys/block/vda/queue/logical_block_size)" = 4096 ]
[ ! -e /dev/vdb ]
insmod /libmd5.ko
insmod /dm-mod.ko
insmod /dm-crypt.ko
slot=$(cat /slot)
outer=$(cat /luks.uuid)
inner=$(cat /swap.uuid)
dmsetup create backing /mapping
cat /session.key | unlock "$slot" "$outer" /dev/dm-0
rm /session.key
[ "$(cat /sys/block/dm-1/dm/name)" = "piano-$slot" ]
dev=$(cat /sys/block/dm-1/dev)
case "$1" in
    resume)
        target=$(resolve "$slot" "$outer" "$inner" /dev/dm-1)
        [ "$target" = "$dev" ]
        echo 'PIANO-RESUME'
        echo "$dev" >/sys/power/resume
        echo '恢复调用返回，拒绝重新初始化交换区。' >&2
        exit 1
        ;;
    save) ;;
    *) exit 1 ;;
esac
if [ "$slot" = ubuntu ]; then
    # 原设备由dm持有，文件系统只能挂载另一个隔离了休眠区域的视图。
    if mount -t ext4 -o ro,noload /dev/vda /mnt 2>/mount-error; then exit 1; fi
    grep -Fq 'Device or resource busy' /mount-error
    dmsetup create filesystem /protected
    [ "$(cat /sys/block/dm-2/dm/name)" = filesystem ]
    mount -t ext4 /dev/dm-2 /mnt
    for file in /mnt/ubuntu/ubuntu.img /mnt/hyperos/ubuntu.img; do
        [ -f "$file" ]
        if dd if="$file" of=/dev/null bs=4096 count=1 2>/read-error; then exit 1; fi
        grep -Fq 'Input/output error' /read-error
    done
    # 恢复后通过同一文件描述符续写，并重新挂载核对磁盘内容。
    exec 5>/mnt/session
    echo before >&5
    sync
fi
/usr/bin/mkswap --quiet --label "$slot" --uuid "$inner" /dev/dm-1
[ "$(resolve "$slot" "$outer" "$inner" /dev/dm-1)" = cold ]
swapon /dev/dm-1
echo "$dev" >/sys/power/resume
[ "$(cat /sys/power/resume)" = "$dev" ]
echo reboot >/sys/power/disk
# 同一个SQLite连接跨越休眠，恢复后才能提交内存中的事务。
sqlite3 -batch -bail :memory: <<'SQL'
CREATE TABLE session(token TEXT);
BEGIN;
INSERT INTO session VALUES (hex(randomblob(16)));
SELECT 'PIANO-BEFORE ' || token FROM session;
.shell echo disk > /sys/power/state
COMMIT;
SELECT 'PIANO-AFTER ' || token FROM session;
SQL
if [ "$slot" = ubuntu ]; then
    echo after >&5
    exec 5>&-
    umount /mnt
    mount -t ext4 -o ro,noload /dev/dm-2 /mnt
    printf 'before\nafter\n' | cmp - /mnt/session
    umount /mnt
    echo 'PIANO-FILE'
fi
swapoff /dev/dm-1
[ "$(resolve "$slot" "$outer" "$inner" /dev/dm-1)" = cold ]
echo 'PIANO-DONE'
poweroff -f
