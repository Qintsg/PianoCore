#!/usr/bin/env bash
# 描述：在临时目录获取固定版本的头文件和libfdt，构建ARM64程序并运行实测。
# 项目：Piano Gunyah
# 文件：build.sh
# 作者：Codex
# 日期：2026-12-27
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 1 && $(uname -m) == aarch64 ]] || exit 2
base=$(cd "$(dirname "$0")" && pwd -P)
input=$(realpath -e "$1")
for file in piano.dtb live.dtb a/dtb; do [[ -s $input/$file ]]; done
mkdir -p "$base/private"
work=$(mktemp -d "$base/private/build.XXXXXXXX")
trap 'cd "$base" && rm -r -- "$work"' EXIT
cd "$work"
apt-get download gnu-efi=4.0.0-1 musl-dev=1.2.5-3build1
for package in ./*.deb; do dpkg-deb -x "$package" pkg; done
git clone -q --depth 1 --branch v1.7.2 https://github.com/dgibson/dtc.git dtc
[[ $(git -C dtc rev-parse HEAD) == 2d10aa2afe35527728db30b35ec491ecb6959e5c ]]
uefi=c8ebf96d40573a3dc732aa79621ea673933bfeba
sample=62434e5ebb1a2cdbc0ecaa6193fab34347402c5b
header=uefi/pianoPkg/Library/MemorySerialPortLib/PianoLog.h
mkdir -p "uefi/$(dirname "$header")"
curl -fsSL "https://raw.githubusercontent.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/$uefi/$header" -o "uefi/$header"
curl -fsSL "https://raw.githubusercontent.com/slwyts/Project-SunUEFI/$sample/vendor/piano/dtb/piano.dtb" -o vendor.dtb
make -s -j4 -C "$base" WORK="$work" INPUT="$input" OUT="$work" test
"$base/smoke.sh" --prepare
install -m 600 PianoGunyah.efi "$base/private/PianoGunyah.efi"
echo '已构建private/PianoGunyah.efi'
