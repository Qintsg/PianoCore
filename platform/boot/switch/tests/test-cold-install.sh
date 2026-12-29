#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 test-cold-install.sh
# 作者 Codex
# 日期 2026-12-29
# 用同机历次完整安装文件验证升级中断、重试和未知文件保护。
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 0 ]]
cd "$(dirname "$0")/.."
base=$PWD
work=$(mktemp -d)
trap 'rm -r -- "$work"' EXIT
mkdir "$work"/{release,old,v13,new,empty,upgrade,current,fresh,units,fresh-units}
scripts=(runtime/cold-{esp,theme}.sh ubuntu/cold-{launch,hyperos}.sh)
repo=$(git rev-parse --show-toplevel)
git -C "$repo" archive 8ffa6b5f1e2fcb14e07d24644174fd9eae4b512b:platform/boot/switch "${scripts[@]}" |
    tar -xC "$work/release"
install -m 0755 "${scripts[@]/#/$work/release/}" "$work/old/"
install -m 0600 private/cold-1.2/{profile.sha256,stock-theme.conf,ubuntu-theme.conf,menu} "$work/old/"
git -C "$repo" archive 49b7cb22253b9382fa415cfdf52e1e1d17d9ea20:platform/boot/switch "${scripts[@]}" |
    tar -xC "$work/release"
install -m 0755 "${scripts[@]/#/$work/release/}" "$work/v13/"
install -m 0600 private/cold-1.3/{profile.sha256,stock-theme.conf,ubuntu-theme.conf,menu,legacy-theme.conf,hyperos-theme.conf} "$work/v13/"
git -C "$repo" archive e2bb99387a61eadb1e0155d7f2f6caf4a715d5ea:platform/boot/switch "${scripts[@]}" |
    tar -xC "$work/release"
mkdir "$work/v131"
install -m 0755 "${scripts[@]/#/$work/release/}" "$work/v131/"
install -m 0600 private/cold-1.3.1/{profile.sha256,menu,*-theme.conf} "$work/v131/"
install -m 0755 "${scripts[@]}" "$work/new/"
install -m 0600 private/cold-1.3.1/{profile.sha256,menu,*-theme.conf} "$work/new/"
cd "$work"
cmp old/ubuntu-theme.conf new/legacy-theme.conf
# 同次开机升级时，两端脚本不能沿用旧服务留下的返回许可。
for script in cold-esp.sh cold-hyperos.sh; do
    grep -Fxq 'arrival=/run/piano-cold-from-android' "v13/$script"
    grep -Fxq 'arrival=/run/piano-cold-from-android-1.3.1' "new/$script"
done
cmp v13/ubuntu-theme.conf new/v13-ubuntu-theme.conf
cmp v13/hyperos-theme.conf new/v13-hyperos-theme.conf
cmp old/profile.sha256 new/profile.sha256
pub=$base/ubuntu/publish-cold.sh
unit=piano-cold-restore.service
install -m 0644 "$base/ubuntu/$unit" units/
inode=$(stat -c %i "units/$unit")
cp -a old upgrade/piano-switch
chmod 0755 upgrade/piano-switch
# 新目录写完脚本后，缺少新版配置必须保留原安装。
if bash "$pub" old old upgrade units 2> refusal; then exit 1; fi
grep -Fq 'hyperos-theme.conf' refusal
diff -qr old upgrade/piano-switch
[[ $(ls -A upgrade) == piano-switch ]]
cp "$base/ubuntu/piano-cold-restore.service" upgrade/piano-switch/
if bash "$pub" new old upgrade units; then exit 1; fi
cmp "$base/ubuntu/piano-cold-restore.service" upgrade/piano-switch/piano-cold-restore.service
rm upgrade/piano-switch/piano-cold-restore.service
bash "$pub" new old upgrade units
diff -qr new upgrade/piano-switch
bash "$pub" new new upgrade units
cp -a v13 current/piano-switch
chmod 0755 current/piano-switch
bash "$pub" v131 v13 current units
diff -qr v131 current/piano-switch
bash "$pub" new v131 current units
[[ $(stat -c %i "units/$unit") == "$inode" ]]
cmp "$base/ubuntu/$unit" "units/$unit"
# 新装中断时服务暂存文件也应清理，可直接用完整配置重试。
if bash "$pub" old empty fresh fresh-units 2> refusal; then exit 1; fi
grep -Fq 'hyperos-theme.conf' refusal
[[ -z $(ls -A fresh) && -z $(ls -A fresh-units) ]]
bash "$pub" new empty fresh fresh-units
[[ $(ls -A fresh-units) == "$unit" && $(stat -c %a "fresh-units/$unit") == 644 ]]
cmp "$base/ubuntu/$unit" "fresh-units/$unit"
for parent in upgrade current fresh; do
    [[ $(ls -A "$parent") == piano-switch ]]
    diff -qr new "$parent/piano-switch"
    for entry in "$parent"/piano-switch/*; do
        case "$entry" in *.sh) mode=755 ;; *) mode=600 ;; esac
        [[ $(stat -c %a "$entry") == "$mode" ]]
    done
done
echo '新装、配置不完整、保留其他文件、整目录升级和重复安装均通过。'
