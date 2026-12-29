#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 publish-cold.sh
# 作者 Codex
# 日期 2026-12-29
# 把整套切换器准备在目标文件系统中，再用一次目录交换完成升级。
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
[[ $# == 4 && -d $1 && -d $2 && -d $3 && -d $4 ]]
unit=piano-cold-restore.service
unit_src=$(dirname "$(realpath -e "$0")")/$unit
unit_dir=$(realpath -e -- "$4")
unit_stage=
src=$1
reference=$2
parent=$(realpath -e -- "$3")
dest=$parent/piano-switch
if [[ $EUID == 0 ]]; then
    [[ $parent == /usr/local/lib && $unit_dir == /etc/systemd/system ]]
    exec 9>/run/piano-switch-hyperos.lock
    flock -n 9
    [[ ! -e /run/piano-cold ]]
fi
scripts=(cold-{esp,theme,launch,hyperos}.sh)
configs=(profile.sha256 stock-theme.conf ubuntu-theme.conf menu hyperos-theme.conf legacy-theme.conf v13-ubuntu-theme.conf v13-hyperos-theme.conf)
stage=$(mktemp -d "$parent/.piano-switch.XXXXXXXX")
cleanup() {
    if [[ -n $unit_stage && -f $unit_stage ]]; then rm -- "$unit_stage"; fi
    if [[ -d $stage ]]; then
        for file in "${scripts[@]}" "${configs[@]}"; do
            if [[ -f $stage/$file ]]; then rm -- "$stage/$file"; fi
        done
        rmdir "$stage"
    fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
# 1.1至1.3.1使用同一个服务。已安装的文件不改动，新装时先在同目录备齐。
[[ -s $unit_src && ! -L $unit_src && ! -L $unit_dir/$unit ]]
if [[ -e $unit_dir/$unit ]]; then
    [[ -f $unit_dir/$unit ]]
    cmp "$unit_src" "$unit_dir/$unit"
else
    unit_stage=$(mktemp "$unit_dir/.piano-cold.XXXXXXXX")
    install -m 0644 "$unit_src" "$unit_stage"
    cmp "$unit_src" "$unit_stage"
    sync "$unit_stage"
fi
install -m 0755 "${scripts[@]/#/$src/}" "$stage/"
install -m 0600 "${configs[@]/#/$src/}" "$stage/"
for file in "${scripts[@]}" "${configs[@]}"; do
    [[ -s $stage/$file && ! -L $src/$file ]]
    cmp "$src/$file" "$stage/$file"
done
chmod 0755 "$stage"
sync "$stage"/* "$stage"

# 只替换已核对的完整安装，保留未知文件、符号链接和其他版本。
shopt -s dotglob nullglob
expected=("$reference"/*)
[[ ! -L $dest ]]
if [[ -e $dest ]]; then
    [[ -d $dest && $(stat -c %u:%g:%a "$dest") == "$EUID:$(id -g):755" ]]
    current=("$dest"/*)
    [[ ${#current[@]} == ${#expected[@]} && ${#expected[@]} -gt 0 ]]
    for path in "${current[@]}"; do
        name=${path##*/}
        [[ -f $path && ! -L $path && -f $reference/$name && ! -L $reference/$name ]]
        cmp "$reference/$name" "$path"
    done
    mv --no-copy --exchange -T "$stage" "$dest"
else
    [[ ${#expected[@]} == 0 ]]
    mv --no-copy -nT "$stage" "$dest"
    [[ ! -e $stage ]]
fi
sync "$parent"
if [[ -n $unit_stage ]]; then
    mv --no-copy -nT "$unit_stage" "$unit_dir/$unit"
    [[ ! -e $unit_stage ]]
    unit_stage=
    sync "$unit_dir"
fi
