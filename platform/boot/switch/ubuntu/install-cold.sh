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
stage=
cleanup() {
    if [[ -n $stage && -e $stage ]]; then rm -- "$stage"; fi
    rm -r -- "$work"
}
trap cleanup EXIT
base=$(cd "$(dirname "$0")/.." && pwd -P)
unit=piano-cold-restore.service
name=piano-switch-to-android.desktop
scripts=(runtime/cold-{theme,esp}.sh ubuntu/cold-{launch,hyperos}.sh)
previous=
if [[ $# == 1 && ( $1 == --from-1.1 || $1 == --from-1.2 || $1 == --from-1.3 || $1 == --from-1.3.1 ) ]]; then
    # 旧脚本来自本地仓库，设备专用清单和主题仍需保留本机原件。
    previous=$work/previous
    case "$1" in
        --from-1.1) revision=4751c1c72a2124e29fbc70af09b7117116ab2f14; old=cold ;;
        --from-1.2) revision=8ffa6b5f1e2fcb14e07d24644174fd9eae4b512b; old=cold-1.2 ;;
        --from-1.3) revision=49b7cb22253b9382fa415cfdf52e1e1d17d9ea20; old=cold-1.3 ;;
        --from-1.3.1) revision=e2bb99387a61eadb1e0155d7f2f6caf4a715d5ea; old=cold-1.3.1 ;;
    esac
    repo=$(git -C "$base" rev-parse --show-toplevel)
    mkdir -p "$previous/private/$old"
    git -C "$repo" archive "$revision:platform/boot/switch" "${scripts[@]}" \
        "ubuntu/$unit" "ubuntu/$name" | tar -xC "$previous"
    install -m 0600 "$base/private/$old"/{profile.sha256,stock-theme.conf,ubuntu-theme.conf} \
        "$previous/private/$old/"
    if [[ $old == cold-1.3.1 ]]; then
        install -m 0600 "$base/private/$old"/v13-{ubuntu,hyperos}-theme.conf "$previous/private/$old/"
    fi
    if [[ $old == cold-1.3 || $old == cold-1.3.1 ]]; then
        install -m 0600 "$base/private/$old"/{hyperos-theme.conf,legacy-theme.conf} "$previous/private/$old/"
    fi
    if [[ $old != cold ]]; then
        install -m 0600 "$base/private/$old/menu" "$previous/private/$old/"
    fi
elif [[ $# == 2 && $1 == --previous ]]; then
    previous=$(realpath -e "$2")
    [[ -d $previous && ! -L $previous ]]
elif [[ $# != 0 ]]; then
    exit 2
fi
cd "$base"
dest=/usr/local/lib/piano-switch
apps=${XDG_DATA_HOME:-$HOME/.local/share}/applications
for tool in bootctl systemctl setpriv zenity pkexec desktop-file-validate flock pgrep logger; do
    command -v "$tool" >/dev/null
done
desktop-file-validate "ubuntu/$name"
systemd-analyze verify "ubuntu/$unit"
[[ ! -L $apps/$name && ! -L $dest && ! -L /etc/systemd/system/$unit ]]
# 升级时只替换能从旧版源码或本机配置逐项核实的文件。
reference=.
config=private/cold-1.3.1
v13=(profile.sha256 stock-theme.conf ubuntu-theme.conf hyperos-theme.conf legacy-theme.conf menu)
new_files=("${v13[@]}" v13-ubuntu-theme.conf v13-hyperos-theme.conf)
required=("${new_files[@]}")
if [[ -n $previous ]]; then
    reference=$previous
    [[ -d $dest && -f $apps/$name && -f /etc/systemd/system/$unit ]]
    if [[ ! -e $dest/menu && ! -L $dest/menu ]]; then
        config=private/cold
        required=(profile.sha256 stock-theme.conf ubuntu-theme.conf)
    elif [[ ! -e $dest/hyperos-theme.conf && ! -L $dest/hyperos-theme.conf ]]; then
        config=private/cold-1.2
        required=(profile.sha256 stock-theme.conf ubuntu-theme.conf menu)
    elif [[ ! -e $dest/v13-ubuntu-theme.conf && ! -L $dest/v13-ubuntu-theme.conf ]]; then
        config=private/cold-1.3
        required=("${v13[@]}")
    fi
    # 上次若在目录交换后中断，允许用相同的升级命令补完服务和桌面入口。
    if [[ $config == private/cold-1.3.1 ]] && cmp -s ubuntu/cold-hyperos.sh "$dest/cold-hyperos.sh"; then
        reference=.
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
mkdir "$work/installed"
if [[ -e $dest ]]; then
    for file in "${scripts[@]}" "${required[@]/#/$config/}"; do
        install -m 0600 "$reference/$file" "$work/installed/"
    done
fi
install -m 0600 "${scripts[@]}" "${new_files[@]/#/private/cold-1.3.1/}" "$work/"
sudo /bin/bash "$work/cold-hyperos.sh" check
sudo /bin/bash ubuntu/publish-cold.sh "$work" "$work/installed" /usr/local/lib /etc/systemd/system
sudo systemctl daemon-reload
sudo systemctl enable "$unit"
systemctl is-enabled "$unit"
mkdir -p "$apps"
stage=$(mktemp "$apps/.piano-cold.XXXXXXXX")
install -m 0644 "$desktop" "$stage"
mv -T "$stage" "$apps/$name"
stage=
desktop-file-validate "$apps/$name"
echo '已安装当前用户入口和下次启动的恢复服务。'
