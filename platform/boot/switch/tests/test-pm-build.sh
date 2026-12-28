#!/usr/bin/env bash
# 项目 PianoSwitch
# 文件 test-pm-build.sh
# 作者 Codex
# 日期 2026-12-28
# 在独立输出目录编译已经应用补丁的Android 6.6内核对象，不安装或加载内核。
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 2 && -d $1 && -f $2 ]]
src=$(realpath -e "$1")
config=$(realpath -e "$2")
[[ -f $src/kernel/power/piano_sleep.h && -f $src/include/linux/piano_sleep.h ]]
out=$(mktemp -d)
trap 'rm -r -- "$out"' EXIT
build() {
    make -s -j4 -C "$src" ARCH=arm64 LLVM=1 O="$out" "$@"
}
for setting in disable enable; do
    cp "$config" "$out/.config"
    "$src/scripts/config" --file "$out/.config" "--$setting" PIANO_SLEEP_GUARD
    build olddefconfig
    grep -Fxq CONFIG_HIBERNATION=y "$out/.config"
    if [[ $setting == enable ]]; then
        grep -Fxq CONFIG_PIANO_SLEEP_GUARD=y "$out/.config"
        grep -Fxq CONFIG_BLK_DEV_DM=y "$out/.config"
        if grep -Fxq CONFIG_HIBERNATION_SNAPSHOT_DEV=y "$out/.config"; then exit 1; fi
    else
        grep -Fxq CONFIG_HIBERNATION_SNAPSHOT_DEV=y "$out/.config"
        build kernel/power/user.o
    fi
    build kernel/power/hibernate.o kernel/power/swap.o kernel/power/snapshot.o \
          drivers/md/dm.o drivers/md/dm-default-key.o drivers/base/power/main.o
    obj=$out/kernel/power/hibernate.o
    llvm-nm "$obj" > "$out/symbols"
    if [[ $setting == enable ]]; then
        grep -wq piano_sleep_register "$out/symbols"
        for fn in dm_get_md dm_piano_pause dm_piano_release dm_put; do
            grep -Eq " U $fn$" "$out/symbols"
        done
        ld.lld -r "$obj" "$out/drivers/md/dm.o" -o "$out/guard.o"
        llvm-nm --undefined-only "$out/guard.o" > "$out/unresolved"
        if grep -Eq ' U dm_(get_md|piano_pause|piano_release|put)$' "$out/unresolved"; then exit 1; fi
        llvm-objdump -dr --disassemble-symbols=hibernation_available "$obj"
    elif grep -q piano_ "$out/symbols"; then
        exit 1
    fi
    echo "PIANO_SLEEP_GUARD $setting 编译和符号检查通过"
done
