#!/usr/bin/env bash
# 项目 PianoSwitch
# 文件 package-cold.sh
# 作者 Codex
# 日期 2026-12-28
# 绑定本机经过确认的Visor配置，只打包脚本和识别信息。
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 2 && -f $1 && ! -L $1 ]] || exit 2
img=$(realpath -e "$1")
[[ $(stat -c %s "$img") == 536870912 ]]
uuid=$2
[[ $uuid =~ ^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$ ]] || exit 2
base=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$base"
mkdir -p private/cold
work=$(mktemp -d "$base/private/cold-build.XXXXXXXX")
trap 'cd "$base"; rm -r -- "$work"' EXIT
mkdir -p "$work"/EFI/{BOOT,visor,tools} "$work/package"
cd "$work"
files=(EFI/BOOT/BOOTAA64.EFI EFI/visor/boot.conf EFI/tools/AndroidBoot.efi EFI/tools/PianoGunyah.efi)
for item in "${files[@]}"; do
    mcopy -i "$img" "::/$item" "$item"
    [[ -s $item ]]
done
# 已审阅的1.5.7固件和菜单必须一致，避免选中不同位置上的其他系统。
echo 'e544d01e9cc0682f8c406a9ab7e6d07178fe8b444f43386b69c4b9f50bddab4d  EFI/BOOT/BOOTAA64.EFI' | sha256sum -c -
sed "s/@ROOT_PARTUUID@/$uuid/" "$base/scripts/visor-piano.conf.in" | cmp - EFI/visor/boot.conf
sha256sum "${files[@]}" > package/profile.sha256
for item in Image initrd.img piano.dtb; do
    mcopy -i "$img" "::/EFI/piano/$item" "$item"
    [[ -s $item && -f $item ]]
done
mcopy -i "$img" ::/EFI/visor/themes/twilight.conf package/stock-theme.conf
cd package
printf '%s\n' 'background=\EFI\visor\backgrounds\twilight.png' | cmp - stock-theme.conf
{
    cat stock-theme.conf
    printf '%s\n' '# PianoSwitch cold 1.0' 'default=1' 'timeout=5'
} > ubuntu-theme.conf
install -m 0700 "$base"/runtime/cold-{esp,theme}.sh "$base"/android/cold/*.sh .
install -m 0600 "$base"/android/cold/module.prop "$base"/LICENSE .
touch skip_mount
zip -Xq ../cold.zip ./*.sh module.prop LICENSE skip_mount stock-theme.conf ubuntu-theme.conf profile.sha256
install -m 0600 stock-theme.conf ubuntu-theme.conf profile.sha256 "$base/private/cold/"
mv ../cold.zip "$base/private/PianoSwitch-Cold-1.1.zip"
echo '已构建private/PianoSwitch-Cold-1.1.zip及本机配套配置。'
