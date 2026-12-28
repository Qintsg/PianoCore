#!/usr/bin/env bash
# 在私有稀疏文件中复现ext4迁移与F2FS原布局扩容，不操作块设备。
# 项目：小米平板8 Pro双系统维护
# 文件：test-images.sh
# 作者：Codex
# 日期：2026-12-27

set -euo pipefail
umask 077
[[ $EUID != 0 ]] || { echo '仅限普通用户运行。' >&2; exit 1; }
base=$(cd -- "$(dirname -- "$0")" && pwd -P)
tools=$base/private/sunuefi-tools
factory=$base/private/ubuntu-tools/usr/sbin
drivers=/usr/lib/modules/$(uname -r)/kernel/drivers
work=$(mktemp -d "$base/private/trial.XXXXXXXX")
trap 'cd "$base" && rm -r -- "$work"' EXIT
cd "$work"
[[ -r "$drivers/hid/hid-nanosic-wn8030.ko" ]]
[[ -x "$tools/bin/resize.f2fs" && -x "$tools/bin/fsck.f2fs" ]]

truncate -s 256G original.ext4
mkfs.ext4 -q -b 4096 -N 16777216 -m 0 -E lazy_itable_init=1,lazy_journal_init=1 \
    -d "$drivers" original.ext4
e2fsck -fn original.ext4
uuid=$(blkid -p -s UUID -o value original.ext4)
resize2fs original.ext4 60G
e2fsck -fn original.ext4
[[ $(stat -c %s original.ext4) -eq 64424509440 ]]
e2image -ra original.ext4 moved.ext4
truncate -s 192G moved.ext4
resize2fs moved.ext4 192G
e2fsck -fn moved.ext4
[[ $(blkid -p -s UUID -o value moved.ext4) = "$uuid" ]]
[[ $(stat -c %s moved.ext4) -eq 206158430208 ]]
debugfs -R 'dump /hid/hid-nanosic-wn8030.ko extracted.ko' moved.ext4
cmp "$drivers/hid/hid-nanosic-wn8030.ko" extracted.ko

# 使用独立文件中的512字节扇区。实机的GPT采用4096字节扇区。
truncate -s 288591183872 android.f2fs
"$factory/mkfs.f2fs" -t 0 android.f2fs
"$factory/sload.f2fs" -f "$tools/licenses" android.f2fs
uuid=$(blkid -p -s UUID -o value android.f2fs)
printf 'y\n' | "$tools/bin/resize.f2fs" -s -t 429436928 android.f2fs
"$tools/bin/fsck.f2fs" --dry-run --no-kernel-check -N android.f2fs | tee small.log
grep -Fq 'total FS sectors = 429436928 ' small.log
printf 'y\n' | "$tools/bin/resize.f2fs" -P -t 563654656 android.f2fs
printf 'y\n' | "$tools/bin/resize.f2fs" -k -t 563654656 android.f2fs
"$tools/bin/fsck.f2fs" --dry-run --no-kernel-check -N android.f2fs | tee grown.log
grep -Fq 'total FS sectors = 563654656 ' grown.log
[[ $(blkid -p -s UUID -o value android.f2fs) = "$uuid" ]]
echo 'ext4及F2FS镜像演练通过，两个文件系统的UUID均保持不变。'
