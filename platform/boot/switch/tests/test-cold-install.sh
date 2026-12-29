#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 test-cold-install.sh
# 作者 Codex
# 日期 2026-12-29
# 用同机两套完整安装文件验证升级中断、重试和未知文件保护。
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 0 ]]
cd "$(dirname "$0")/.."
base=$PWD
work=$(mktemp -d)
trap 'rm -r -- "$work"' EXIT
mkdir "$work"/{release,old,new,empty,upgrade,fresh,units,fresh-units}
scripts=(runtime/cold-{esp,theme}.sh ubuntu/cold-{launch,hyperos}.sh)
repo=$(git rev-parse --show-toplevel)
git -C "$repo" archive 8ffa6b5f1e2fcb14e07d24644174fd9eae4b512b:platform/boot/switch "${scripts[@]}" |
    tar -xC "$work/release"
install -m 0755 "${scripts[@]/#/$work/release/}" "$work/old/"
install -m 0600 private/cold-1.2/{profile.sha256,stock-theme.conf,ubuntu-theme.conf,menu} "$work/old/"
install -m 0755 "${scripts[@]}" "$work/new/"
install -m 0600 private/cold-1.3/{profile.sha256,stock-theme.conf,ubuntu-theme.conf,menu,legacy-theme.conf,hyperos-theme.conf} "$work/new/"
cd "$work"
cmp old/ubuntu-theme.conf new/legacy-theme.conf
cmp old/profile.sha256 new/profile.sha256
pub=$base/ubuntu/publish-cold.sh
unit=piano-cold-restore.service
install -m 0644 "$base/ubuntu/$unit" units/
inode=$(stat -c %i "units/$unit")
cp -a old upgrade/piano-switch
chmod 0755 upgrade/piano-switch
# 1.2只有四份配置。新目录写完脚本后，缺少两份配置必须保留原安装。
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
[[ $(stat -c %i "units/$unit") == "$inode" ]]
cmp "$base/ubuntu/$unit" "units/$unit"
# 新装中断时服务暂存文件也应清理，可直接用完整配置重试。
if bash "$pub" old empty fresh fresh-units 2> refusal; then exit 1; fi
grep -Fq 'hyperos-theme.conf' refusal
[[ -z $(ls -A fresh) && -z $(ls -A fresh-units) ]]
bash "$pub" new empty fresh fresh-units
[[ $(ls -A fresh-units) == "$unit" && $(stat -c %a "fresh-units/$unit") == 644 ]]
cmp "$base/ubuntu/$unit" "fresh-units/$unit"
for parent in upgrade fresh; do
    [[ $(ls -A "$parent") == piano-switch ]]
    diff -qr new "$parent/piano-switch"
    for entry in "$parent"/piano-switch/*; do
        case "$entry" in *.sh) mode=755 ;; *) mode=600 ;; esac
        [[ $(stat -c %a "$entry") == "$mode" ]]
    done
done
echo '新装、配置不完整、保留其他文件、整目录升级和重复安装均通过。'
