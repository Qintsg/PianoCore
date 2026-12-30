#!/usr/bin/env bash
# 项目 PianoCore
# 文件 test-pm-build.sh
# 作者 Codex
# 日期 2026-12-28
# 在独立输出目录编译已经应用补丁的Android 6.6内核对象，不安装或加载内核。
set -euo pipefail
umask 077
[[ $EUID != 0 && $# == 2 && -d $1 && -f $2 ]]
here=$(cd "$(dirname "$0")" && pwd -P)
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
    build drivers/ufs/core/ufshcd.o drivers/ufs/core/ufshcd-crypto.o \
          kernel/power/hibernate.o kernel/power/swap.o kernel/power/snapshot.o \
          drivers/md/dm.o drivers/md/dm-default-key.o drivers/base/power/main.o \
          drivers/base/dd.o drivers/base/platform.o drivers/scsi/scsi.o \
          block/blk-crypto-profile.o lib/uuid.o \
          drivers/android/vendor_hooks.o kernel/tracepoint.o
    obj=$out/kernel/power/hibernate.o
    ufs=$out/drivers/ufs/core/ufshcd.o
    power=$out/drivers/base/power/main.o
    crypto=$out/block/blk-crypto-profile.o
    llvm-nm "$crypto" > "$out/crypto-symbols"
    llvm-nm "$ufs" > "$out/ufs-symbols"
    llvm-nm "$power" > "$out/power-symbols"
    llvm-nm "$obj" > "$out/symbols"
    llvm-nm "$out/kernel/power/swap.o" > "$out/swap-symbols"
    llvm-nm "$out/drivers/md/dm.o" > "$out/dm-symbols"
    if [[ $setting == enable ]]; then
        # 用本次构建的内核头文件及uuid_null，在ARM64用户进程中验证编号判定。
        if [[ $(uname -m) == aarch64 ]]; then
            clang -O2 -std=gnu11 -D__KERNEL__ -nostdinc -isystem "$(clang -print-resource-dir)/include" \
                -I"$src/arch/arm64/include" -I"$out/arch/arm64/include/generated" \
                -I"$src/include" -I"$out/include" -I"$src/arch/arm64/include/uapi" \
                -I"$out/arch/arm64/include/generated/uapi" -I"$src/include/uapi" \
                -I"$out/include/generated/uapi" -include linux/kconfig.h -include linux/compiler_types.h \
                "$here/test-binding.c" "$out/lib/uuid.o" -Wl,--gc-sections -o "$out/test-binding"
            "$out/test-binding"
            echo '休眠编号关联条件检查通过'
        fi
        grep -wq piano_sleep_register "$out/symbols"
        grep -Eq ' T piano_uncertain_header$' "$out/symbols"
        grep -Eq ' U piano_uncertain_header$' "$out/swap-symbols"
        grep -Eq ' T piano_snapshot_id$' "$out/symbols"
        grep -Eq ' U piano_snapshot_id$' "$out/swap-symbols"
        for fn in swsusp_write swsusp_read; do
            llvm-objdump -dr --disassemble-symbols="$fn" "$out/kernel/power/swap.o" > "$out/$fn"
            grep -Eq 'R_AARCH64_CALL26[[:space:]]+piano_snapshot_id$' "$out/$fn"
        done
        grep -Eq ' U blkdev_issue_flush$' "$out/swap-symbols"
        grep -Eq ' t piano_resume_store$' "$out/symbols"
        if grep -Eq ' t resume_store$' "$out/symbols"; then exit 1; fi
        grep -Eq ' t piano_ufs_reprogram$' "$out/symbols"
        grep -Eq ' T piano_sleep_authorize$' "$out/symbols"
        grep -Eq ' T piano_sleep_has_supplier$' "$out/power-symbols"
        grep -Eq ' T piano_reprogram_slots$' "$out/crypto-symbols"
        required=(dm_get_md dm_piano_pause dm_piano_idle dm_piano_release dm_put scsi_device_put
                  piano_reprogram_slots uuid_gen uuid_null
                  piano_sleep_has_supplier device_is_bound platform_bus_type platform_pm_restore
                  ufshcd_piano_owner ufshcd_piano_link_off android_rvh_probe_register
                  __tracepoint_android_rvh_ufs_reprogram_all_keys)
        for fn in "${required[@]}"; do
            grep -Eq " U $fn$" "$out/symbols"
        done
        checks=(piano_check_key piano_keys_protected piano_block_keys piano_reset_failed)
        for fn in "${checks[@]}"; do
            grep -Eq " U $fn$" "$out/crypto-symbols"
            grep -Eq " T $fn$" "$out/symbols"
        done
        # 确认取槽快慢路径、后续重置和恢复回调各自引用对应检查。
        llvm-objdump -dr --disassemble-symbols=blk_crypto_get_keyslot "$crypto" > "$out/get-slot"
        llvm-objdump -dr --disassemble-symbols=blk_crypto_reprogram_all_keys "$crypto" > "$out/reset"
        llvm-objdump -dr --disassemble-symbols=piano_ufs_reprogram "$obj" > "$out/restore"
        [[ $(grep -Ec 'R_AARCH64_CALL26[[:space:]]+piano_check_key$' "$out/get-slot") -ge 2 ]]
        for path in get-slot reset; do
            for fn in "${checks[@]}"; do
                grep -Eq "R_AARCH64_(CALL|JUMP)26[[:space:]]+$fn$" "$out/$path"
            done
        done
        llvm-objdump -dr --disassemble-symbols=piano_reprogram_slots "$crypto" > "$out/batch"
        grep -Eq 'R_AARCH64_CALL26[[:space:]]+piano_check_key$' "$out/batch"
        grep -Eq 'R_AARCH64_CALL26[[:space:]]+piano_reprogram_slots$' "$out/restore"
        hooks=(piano_sleep_ufs_begin piano_sleep_ufs_end)
        for fn in "${hooks[@]}"; do
            grep -Eq " U $fn$" "$out/ufs-symbols"
            grep -Eq " T $fn$" "$out/symbols"
        done
        grep -q 'android_rvh_ufs_reprogram_all_keys' "$out/ufs-symbols"
        grep -Eq ' T ufshcd_piano_owner$' "$out/ufs-symbols"
        ld.lld -r "$obj" "$power" "$out/lib/uuid.o" "$out/kernel/power/swap.o" "$ufs" "$out/drivers/ufs/core/ufshcd-crypto.o" \
            "$out/drivers/base/dd.o" "$out/drivers/base/platform.o" "$out/drivers/md/dm.o" \
            "$out/drivers/scsi/scsi.o" "$crypto" "$out/kernel/tracepoint.o" \
            "$out/drivers/android/vendor_hooks.o" -o "$out/guard.o"
        llvm-nm --undefined-only "$out/guard.o" > "$out/unresolved"
        for fn in "${required[@]}" "${hooks[@]}" "${checks[@]}" piano_snapshot_id piano_uncertain_header ufshcd_crypto_enable \
                  __traceiter_android_rvh_ufs_reprogram_all_keys; do
            if grep -Eq " U $fn$" "$out/unresolved"; then
                echo "部分链接缺少 $fn" >&2
                exit 1
            fi
        done
        llvm-objdump -dr --disassemble-symbols=hibernation_available "$obj"
    else
        grep -Eq ' t resume_store$' "$out/symbols"
        if grep -q piano_ "$out/symbols" "$out/swap-symbols" "$out/ufs-symbols" "$out/dm-symbols" "$out/power-symbols" "$out/crypto-symbols"; then
            exit 1
        fi
    fi
    echo "PIANO_SLEEP_GUARD $setting 编译和符号检查通过"
done
