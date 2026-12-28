#!/usr/bin/env bash
# 离线核对原厂KeyMint启动条件、存储加密和UFS恢复调用
# 项目 PianoSwitch
# 文件 audit-keymint.sh
# 作者 Qintsg、Codex
# 日期 2026-12-28
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 2 && -f $1 && -f $2 ]] || {
    echo '请用普通用户运行 bash audit-keymint.sh vendor_a.img vendor_ramdisk00' >&2
    exit 2
}
vendor=$(realpath "$1")
ramdisk=$(realpath "$2")
work=$(mktemp -d)
trap 'rm -r -- "$work"' EXIT
cd "$work"
for rc in android.hardware.security.keymint-service-qti qseecomd; do
    dump.erofs --cat --path="/etc/init/$rc.rc" "$vendor" |
        grep -E '^(on |service | +class | +start | +stop )'
done
for binary in hw/android.hardware.security.keymint-service-qti qseecomd; do
    dump.erofs --cat --path="/bin/$binary" "$vendor" > service
    echo "/vendor/bin/$binary"
    readelf -d service | grep -E 'libbinder_ndk|libqtikeymint|libQSEEComAPI|libminkdescriptor|libdmabufheap'
done
lz4 -dc "$ramdisk" | cpio -id --quiet --no-absolute-filenames \
    first_stage_ramdisk/fstab.qcom lib/modules/ufs_qcom.ko
awk '$2=="/data" || $2=="/metadata" { print $2,$3,$5 }' first_stage_ramdisk/fstab.qcom | sort -u
for pair in ufs_qcom_system_restore:ufshcd_system_restore \
            ufshcd_system_restore:ufshcd_system_resume \
            ufshcd_crypto_enable:blk_crypto_reprogram_all_keys; do
    echo "${pair%:*}"
    objdump -dr --disassemble="${pair%:*}" lib/modules/ufs_qcom.ko | grep -w "${pair#*:}"
done
