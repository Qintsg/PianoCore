#!/usr/bin/env bash
# 项目 PianoSwitch
# 文件 install-cold.sh
# 作者 Codex
# 日期 2026-12-28
# 安装只读预检、恢复服务与用户桌面入口。安装过程不会登记目标或申请重启。
set -euo pipefail
[[ $EUID != 0 ]] || exit 2
umask 077
work=$(mktemp -d /tmp/piano-cold.XXXXXXXX)
trap 'rm -r -- "$work"' EXIT
base=$(cd "$(dirname "$0")/.." && pwd -P)
unit=piano-cold-restore.service
name=piano-switch-to-android.desktop
scripts=(runtime/cold-{theme,esp}.sh ubuntu/cold-{launch,hyperos}.sh)
previous=
if [[ $# == 1 && $1 == --from-1.1 ]]; then
    # 旧脚本来自本地仓库，设备专用清单和主题仍需保留本机原件。
    previous=$work/previous
    revision=4751c1c72a2124e29fbc70af09b7117116ab2f14
    repo=$(git -C "$base" rev-parse --show-toplevel)
    mkdir -p "$previous/private/cold"
    git -C "$repo" archive "$revision:platform/boot/switch" "${scripts[@]}" \
        "ubuntu/$unit" "ubuntu/$name" | tar -xC "$previous"
    install -m 0600 "$base"/private/cold/{profile.sha256,stock-theme.conf,ubuntu-theme.conf} \
        "$previous/private/cold/"
elif [[ $# == 2 && $1 == --previous ]]; then
    previous=$(realpath -e "$2")
    [[ -d $previous && ! -L $previous ]]
elif [[ $# != 0 ]]; then
    exit 2
fi
cd "$base"
dest=/usr/local/lib/piano-switch
apps=${XDG_DATA_HOME:-$HOME/.local/share}/applications
for tool in bootctl systemctl zenity pkexec desktop-file-validate flock pgrep logger; do
    command -v "$tool" >/dev/null
done
desktop-file-validate "ubuntu/$name"
systemd-analyze verify "ubuntu/$unit"
[[ ! -L $apps/$name && ! -L $dest && ! -L /etc/systemd/system/$unit ]]
# 升级时只替换能从旧版源码或本机配置逐项核实的文件。
reference=.
config=private/cold-1.2
required=(profile.sha256 stock-theme.conf ubuntu-theme.conf menu)
if [[ -n $previous ]]; then
    reference=$previous
    [[ -d $dest && -f $apps/$name && -f /etc/systemd/system/$unit ]]
    if [[ ! -e $dest/menu && ! -L $dest/menu ]]; then
        config=private/cold
        required=(profile.sha256 stock-theme.conf ubuntu-theme.conf)
    fi
fi
desktop=ubuntu/$name
if [[ -e $apps/$name ]] && ! cmp -s "$reference/$desktop" "$apps/$name"; then
    gjs -m ubuntu/hidden-desktop.js "$reference/$desktop" "$work/$name"
    cmp "$work/$name" "$apps/$name"
    gjs -m ubuntu/hidden-desktop.js "$desktop" "$work/$name"
    desktop=$work/$name
fi
if [[ -e /etc/systemd/system/$unit ]]; then cmp "$reference/ubuntu/$unit" "/etc/systemd/system/$unit"; fi
if [[ -e $dest ]]; then
    [[ $(stat -c '%u:%g:%a' "$dest") == 0:0:755 ]]
    for file in "${scripts[@]}" "${required[@]/#/$config/}"; do
        [[ ! -L $dest/${file##*/} ]]
        if [[ -e $dest/${file##*/} || -n $previous ]]; then
            sudo cmp "$reference/$file" "$dest/${file##*/}"
        fi
    done
fi
install -m 0600 "${scripts[@]}" private/cold-1.2/{profile.sha256,stock-theme.conf,ubuntu-theme.conf,menu} "$work/"
sudo /bin/bash "$work/cold-hyperos.sh" check
sudo install -d -m 0755 "$dest"
sudo install -m 0755 "$work"/cold-{esp,theme,launch,hyperos}.sh "$dest/"
sudo install -m 0600 "$work"/{profile.sha256,stock-theme.conf,ubuntu-theme.conf,menu} "$dest/"
sudo install -m 0644 "ubuntu/$unit" "/etc/systemd/system/$unit"
sudo systemctl daemon-reload
sudo systemctl enable "$unit"
systemctl is-enabled "$unit"
mkdir -p "$apps"
stage=$(mktemp "$apps/.piano-cold.XXXXXXXX")
install -m 0644 "$desktop" "$stage"
mv -T "$stage" "$apps/$name"
desktop-file-validate "$apps/$name"
echo '已安装当前用户入口和下次启动的恢复服务。'
