#!/usr/bin/env bash
# 项目 PianoCore
# 文件：audit-ramdisk.sh
# 作者：Codex
# 日期：2026-12-28
# 只在普通用户临时目录中分析原厂vendor_boot副本，绝不加载模块。
set -euo pipefail
umask 077
export LC_ALL=C
[[ $EUID != 0 && $# == 1 && -f $1 ]]
image=$(realpath -e "$1")
early=$(cd "$(dirname "$0")/../android/early" && pwd -P)
work=$(mktemp -d)
trap 'rm -r -- "$work"' EXIT
cd "$work"
unpack_bootimg --boot_img "$image" --out vendor > unpack.log
[[ -f vendor/vendor_ramdisk00 && ! -e vendor/vendor_ramdisk01 ]]
lz4 -dc vendor/vendor_ramdisk00 | cpio -id --quiet --no-absolute-filenames \
    'lib/modules/*.ko' 'lib/modules/modules.*' 'first_stage_ramdisk/fstab.qcom'
patch --batch --fuzz=0 -p1 --output=lib/modules/modules.load.piano < "$early/early-qtee.patch"
cd lib/modules
rel=$(modinfo -F vermagic ./smcinvoke_dlkm.ko | cut -d' ' -f1)
[[ $rel =~ ^[0-9]+\.[0-9]+\.[a-zA-Z0-9._+-]+$ ]]
echo "模块版本 $rel"
mkdir "$rel"
mv ./*.ko "$rel/"
depmod -b "$work" "$rel"
dependencies() {
    modprobe -C /dev/null -d "$work" -S "$rel" --show-depends "$1" | awk '$1=="insmod"{print $2}' | xargs -r basename -a
}
for list in modules.load modules.load.recovery modules.load.piano; do
    while IFS= read -r item || [[ -n $item ]]; do
        [[ $item =~ ^[a-zA-Z0-9._+-]+\.ko$ ]]
        dependencies "${item%.ko}"
    done < "$list" > "$list.all"
    sort -u "$list.all" > "$list.sorted"
    echo "$list 涉及的QTEE模块"
    grep -Ex '(smcinvoke_dlkm|mem_object|qseecom_proxy|si_core_module|qcom-scm)\.ko' "$list.sorted" || [[ $? == 1 ]]
done
dependencies smcinvoke_dlkm > required
grep -Fxq smcinvoke_dlkm.ko required
echo '普通启动清单未覆盖的模块，按依赖顺序'
awk 'NR==FNR{loaded[$1]=1;next} !($1 in loaded)' modules.load.sorted required > missing
cat missing
while IFS= read -r item; do
    grep -Fxq "$item" modules.load.recovery.sorted
done < missing
sort -u modules.load.sorted required > expected
diff -u expected modules.load.piano.sorted
echo '实际应用补丁后，普通启动清单增加的依赖与通信模块所需依赖一致。未加载模块。'
echo '存储挂载选项'
awk '$2=="/data" || $2=="/metadata" {print $2,$3,$5}' "$work/first_stage_ramdisk/fstab.qcom" | sort -u
