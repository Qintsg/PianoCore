#!/usr/bin/env bash
# 项目：小米平板8 Pro双系统维护
# 文件：build-visor.sh
# 作者：Codex
# 日期：2026-12-27
# 在临时源码副本里构建带ESP单次请求的Visor，不访问本机启动分区。

set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 1 ]] || { echo '普通用户运行，参数为Visor源码仓库路径。' >&2; exit 1; }
base=$(cd "$(dirname "$0")/.." && pwd -P)
source_repo=$(realpath "$1")
revision=71a05b5945e37903cfeeaf69c76220fdf5861ac9
mkdir -p "$base/private"
work=$(mktemp -d "$base/private/visor.XXXXXXXX")
trap 'cd "$base" && rm -r -- "$work"' EXIT
git -C "$source_repo" archive "$revision" Makefile PKGBUILD src tools features assets | tar -x -C "$work"
cd "$work"
patch --batch --fuzz=0 -p1 < "$base/uefi/visor-v1.5.7.patch"
install -m 0644 "$base/uefi/piano_route.h" src/boot/
make -j4 ARCH=aarch64 PROFILE=full VISOR_VERSION=1.5.7-piano-once
file visor_aa64.efi | grep -F 'EFI (application), ARM64'
strings -el visor_aa64.efi | grep -Fx 'loader: consumed piano next-os.once'
install -m 0600 visor_aa64.efi "$base/private/Visor-Piano-Once.efi"
install -m 0600 "$base/uefi/Visor-LICENSE.txt" "$base/private/Visor-LICENSE.txt"
