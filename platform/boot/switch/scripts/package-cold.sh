#!/usr/bin/env bash
# 项目 PianoSwitch
# 文件 package-cold.sh
# 作者 Codex
# 日期 2026-12-28
# 按本机Visor菜单打包脚本和识别信息，不挂载或修改启动卷。
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 2 && -f $1 && ! -L $1 ]] || exit 2
img=$(realpath -e "$1")
[[ $(stat -c %s "$img") == 536870912 ]]
uuid=$2
[[ $uuid =~ ^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$ ]] || exit 2
base=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$base"
mkdir -p private/cold-1.3.1
work=$(mktemp -d)
trap 'cd "$base"; rm -r -- "$work"' EXIT
mkdir -p "$work"/EFI/{BOOT,visor,tools} "$work/package"
cd "$work"
loader='e544d01e9cc0682f8c406a9ab7e6d07178fe8b444f43386b69c4b9f50bddab4d  EFI/BOOT/BOOTAA64.EFI'
menu=EFI/visor/boot.conf
sed "s/@ROOT_PARTUUID@/$uuid/" "$base/scripts/visor-piano.conf.in" > dual
# 模板最后8行是空行和完整的Ubuntu项，与本机安装Auth、Hall时复用的片段一致。
tail -n 8 dual > ubuntu
{
    cat dual
    sed 's/"Ubuntu"/"Ubuntu Auth"/;s/PianoGunyah\.efi/PianoAuth.efi/' ubuntu
    sed 's/"Ubuntu"/"Ubuntu Hall"/;s/PianoGunyah\.efi/PianoHall.efi/;s/initrd\.img/hall.img/; /cmdline = /s/"$/ smp2p_sleepstate.enabled=1"/' ubuntu
} > hall
files=(EFI/BOOT/BOOTAA64.EFI EFI/tools/AndroidBoot.efi EFI/tools/PianoGunyah.efi "$menu")
for item in "${files[@]}"; do
    mcopy -i "$img" "::/$item" "$item"
    [[ -s $item ]]
done
echo "$loader" | sha256sum -c -
if cmp -s dual "$menu"; then
    echo dual > package/menu
elif cmp -s hall "$menu"; then
    echo hall > package/menu
else
    echo '未登记的Visor菜单，停止打包。' >&2
    exit 3
fi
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
} > legacy-theme.conf
# 此处绑定的Visor按入口名称选中系统。旧版临时主题仅用于撤销未完成的请求。
for target in ubuntu hyperos; do
    case "$target" in
        ubuntu) title=Ubuntu; old=1 ;;
        hyperos) title=HyperOS; old=0 ;;
    esac
    {
        cat stock-theme.conf
        printf '%s\n' '# PianoSwitch cold 1.3.1' "default=$title" 'timeout=2'
    } > "$target-theme.conf"
    {
        cat stock-theme.conf
        printf '%s\n' '# PianoSwitch cold 1.3' "default=$old" 'timeout=2'
    } > "v13-$target-theme.conf"
done
install -m 0700 "$base"/runtime/cold-{esp,theme}.sh "$base"/android/cold/*.sh .
install -m 0600 "$base"/android/cold/module.prop "$base"/LICENSE .
touch skip_mount
zip -Xq ../cold.zip ./*.sh module.prop LICENSE skip_mount ./*-theme.conf profile.sha256
install -m 0600 ./*-theme.conf profile.sha256 menu "$base/private/cold-1.3.1/"
mv ../cold.zip "$base/private/PianoSwitch-Cold-1.3.1.zip"
echo '已构建private/PianoSwitch-Cold-1.3.1.zip及本机配套配置。'
