#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 check-build.sh
# 作者 Codex
# 日期 2026-12-28
# 用小米性能版配置编译硬件标识驱动及其调用者，仅对照离线模块的公开接口。
set -euo pipefail
umask 077
export LC_ALL=C
[[ $EUID != 0 && $# == 2 && -d $1 && -d $2 ]] || exit 2
src=$(realpath -e "$1")
modules=$(realpath -e "$2")
base=$(cd "$(dirname "$0")" && pwd -P)
for name in hwid socinfo qcom_ice ufshcd-crypto-qti; do
    [[ -s $modules/$name.ko ]]
done
for name in Kconfig Makefile hwid.h hwid.c; do
    cmp "$base/hwid/$name" "$src/drivers/misc/hwid/$name"
done
[[ -f $src/drivers/power/supply/mca/Kconfig && -f $src/include/linux/piano_sleep.h ]]
mkdir -p "$base/private"
out=$(mktemp -d "$base/private/objects.XXXXXXXX")
trap 'rm -r -- "$out"' EXIT

build() {
    make -s -j2 -C "$src" ARCH=arm64 LLVM=1 O="$out" KBUILD_SYMTYPES=1 "$@"
}

conf=$src/arch/arm64/configs
cd "$out"
"$src/scripts/kconfig/merge_config.sh" -m -O "$out" "$conf/gki_defconfig" \
    "$conf/vendor/sun_perf.config" "$conf/vendor/piano_perf.config"
"$src/scripts/config" --file "$out/.config" -e PIANO_SLEEP_GUARD
build olddefconfig
for flag in MI_HARDWARE_ID=m FINGERPRINT_MI_FP=m SIDE_FINGERPRINT=y \
            MODVERSIONS=y PIANO_SLEEP_GUARD=y SCSI_UFS_CRYPTO=y; do
    grep -Fxq "CONFIG_$flag" .config
done

build drivers/misc/hwid/hwid.o drivers/soc/qcom/socinfo.o \
    drivers/ufs/host/ufshcd-crypto-qti.o drivers/soc/qcom/ice.o drivers/ufs/host/ufs-qcom.o
build drivers/usb/phy/phy-msm-ssusb-qmp.o drivers/input/fingerprint/mi_fp/mi_fp.o \
    drivers/usb/dwc3/dwc3-msm-core.o drivers/usb/repeater/repeater-qti-pmic-eusb2.o \
    drivers/gpio/gpio-tiantong-msc06a-o1.o drivers/soc/qcom/wcd939x-i2c.o \
    sound/usb/usb_audio_qmi_svc.o
echo '小米配置和七处调用者编译通过，已链接mi_fp.o。'

# 以kmod读取的原厂导出清单为准，逐条检查Kbuild生成的符号版本。
compare_exports() {
    local name=$1 versions=$2 crc symbol
    modprobe --show-exports "$modules/$name.ko" > "$name.exports"
    [[ -s $name.exports ]]
    [[ $(wc -l < "$name.exports") == "$(grep -c '^#SYMVER ' "$versions")" ]]
    while read -r crc symbol; do
        if ! grep -Fxq "#SYMVER $symbol $crc" "$versions"; then
            printf '%s 原厂符号 %s %s 与本次编译不一致\n' "$name" "$symbol" "$crc" >&2
            grep -F "#SYMVER $symbol " "$versions" >&2
            return 1
        fi
    done < "$name.exports"
    echo "$name 的 $(wc -l < "$name.exports") 个导出符号版本一致。"
}

modinfo -F parmtype "$modules/hwid.ko" | sort > stock.params
llvm-readelf -p .modinfo drivers/misc/hwid/hwid.o |
    sed -n 's/.*parmtype=//p' | sort > build.params
[[ $(wc -l < stock.params) == 4 ]]
diff -u stock.params build.params
compare_exports hwid drivers/misc/hwid/.hwid.o.cmd
modprobe --show-exports "$modules/socinfo.ko" > socinfo.exports
grep -w 'socinfo_get_id$' socinfo.exports > socinfo.id
read -r soc_crc soc_symbol < socinfo.id
grep -Fxq "#SYMVER $soc_symbol $soc_crc" drivers/soc/qcom/.socinfo.o.cmd
echo 'hwid参数类型和socinfo_get_id符号版本一致。'
compare_exports qcom_ice drivers/soc/qcom/.ice.o.cmd
compare_exports ufshcd-crypto-qti drivers/ufs/host/.ufshcd-crypto-qti.o.cmd
