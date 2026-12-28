#!/usr/bin/env bash
# 项目 PianoSwitch
# 文件 install-cold.sh
# 作者 Codex
# 日期 2026-12-28
# 安装只读预检、恢复服务与用户桌面入口。安装过程不会登记目标或申请重启。
set -euo pipefail
[[ $EUID != 0 ]] || exit 2
previous=
if [[ $# == 2 && $1 == --previous ]]; then
    previous=$(realpath -e "$2")
    [[ -d $previous && ! -L $previous ]]
elif [[ $# != 0 ]]; then
    exit 2
fi
cd "$(dirname "$0")/.."
dest=/usr/local/lib/piano-switch
unit=piano-cold-restore.service
name=piano-switch-to-android.desktop
apps=${XDG_DATA_HOME:-$HOME/.local/share}/applications
for tool in bootctl systemctl zenity pkexec desktop-file-validate flock pgrep logger; do
    command -v "$tool" >/dev/null
done
desktop-file-validate "ubuntu/$name"
systemd-analyze verify "ubuntu/$unit"
[[ ! -L $apps/$name && ! -L $dest && ! -L /etc/systemd/system/$unit ]]
# 升级时只替换能从旧版源码或本机配置逐项核实的文件。
reference=.
if [[ -n $previous ]]; then
    reference=$previous
    [[ -d $dest && -f $apps/$name && -f /etc/systemd/system/$unit ]]
fi
if [[ -e $apps/$name ]]; then cmp "$reference/ubuntu/$name" "$apps/$name"; fi
if [[ -e /etc/systemd/system/$unit ]]; then cmp "$reference/ubuntu/$unit" "/etc/systemd/system/$unit"; fi
if [[ -e $dest ]]; then
    [[ $(stat -c '%u:%g:%a' "$dest") == 0:0:755 ]]
    for file in runtime/cold-{theme,esp}.sh ubuntu/cold-{launch,hyperos}.sh private/cold/{profile.sha256,stock-theme.conf,ubuntu-theme.conf}; do
        [[ ! -L $dest/${file##*/} ]]
        if [[ -e $dest/${file##*/} || -n $previous ]]; then
            sudo cmp "$reference/$file" "$dest/${file##*/}"
        fi
    done
fi
work=$(mktemp -d)
trap 'rm -r -- "$work"' EXIT
install -m 0600 runtime/cold-{esp,theme}.sh ubuntu/cold-{launch,hyperos}.sh private/cold/{profile.sha256,stock-theme.conf,ubuntu-theme.conf} "$work/"
sudo /bin/bash "$work/cold-hyperos.sh" check
sudo install -d -m 0755 "$dest"
sudo install -m 0755 "$work"/cold-{esp,theme,launch,hyperos}.sh "$dest/"
sudo install -m 0600 "$work"/{profile.sha256,stock-theme.conf,ubuntu-theme.conf} "$dest/"
sudo install -m 0644 "ubuntu/$unit" "/etc/systemd/system/$unit"
sudo systemctl daemon-reload
sudo systemctl enable "$unit"
systemctl is-enabled "$unit"
install -Dm 0644 "ubuntu/$name" "$apps/$name"
desktop-file-validate "$apps/$name"
echo '已安装当前用户入口和下次启动的恢复服务。'
