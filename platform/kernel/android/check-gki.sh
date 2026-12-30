#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 check-gki.sh
# 作者 Codex
# 日期 2026-12-28
# 从按文档准备的独立构建目录链接ARM64内核和模块，核对原厂依赖，不安装产物。
set -euo pipefail
umask 077
export LC_ALL=C
if [[ $EUID == 0 || $# -lt 3 ]]; then
    echo '请用普通用户执行 bash check-gki.sh 内核源码 构建目录 原厂模块目录 [--all ...]' >&2
    exit 2
fi
src=$(realpath -e "$1")
out=$(realpath -e "$2")
modules=$(realpath -e "$3")
shift 3
here=$(cd "$(dirname "$0")" && pwd -P)
[[ $src != "$out" && -s $out/.config && -s $out/abi_symbollist.raw && -s $out/stg.proto ]]
sort -cu "$out/abi_symbollist.raw"
if grep -Evq '^[A-Za-z0-9_.]+$' "$out/abi_symbollist.raw"; then
    echo 'GKI清单存在异常条目，请检查符号清单之间的换行。' >&2
    exit 1
fi
[[ $(git -C "$src" rev-parse HEAD) == 68323fb3917dc7f98c929075e8833fb9c2e605b5 ]]
[[ -s $src/kernel/power/piano_sleep.h && -s $src/include/linux/piano_sleep.h ]]
[[ ${JOBS:-2} =~ ^[1-9][0-9]*$ ]]
build() {
    make -s -j"${JOBS:-2}" -C "$src" ARCH=arm64 LLVM=1 O="$out" "$@" >&2
}
build olddefconfig
for setting in PIANO_SLEEP_GUARD HIBERNATION MODVERSIONS TRIM_UNUSED_KSYMS \
               DM_CRYPT DM_DEFAULT_KEY F2FS_FS FS_ENCRYPTION_INLINE_CRYPT \
               BLK_INLINE_ENCRYPTION SCSI_UFS_CRYPTO SECURITY_SELINUX \
               MODULE_SIG_PROTECT MODULE_SIG_ALL CFI_CLANG DEBUG_INFO_BTF WERROR; do
    if ! grep -Fxq "CONFIG_$setting=y" "$out/.config"; then
        echo "缺少原厂配置或实验保护选项 $setting" >&2
        exit 1
    fi
done
grep -Fxq 'CONFIG_UNUSED_KSYMS_WHITELIST="abi_symbollist.raw"' "$out/.config"
if grep -Fxq 'CONFIG_HIBERNATION_SNAPSHOT_DEV=y' "$out/.config"; then
    echo '实验配置不允许用户空间直接操作快照。' >&2
    exit 1
fi
build vmlinux modules
[[ -s $out/vmlinux && -s $out/Module.symvers ]]
symbols=$(mktemp)
trap 'rm -- "$symbols"' EXIT
llvm-nm --defined-only "$out/vmlinux" > "$symbols"
for fn in piano_sleep_register piano_snapshot_id piano_resume_store piano_uncertain_header piano_ufs_reprogram piano_sleep_ufs_begin \
          piano_sleep_authorize piano_sleep_has_supplier piano_sleep_ufs_end \
          piano_check_key piano_keys_protected piano_block_keys piano_reset_failed piano_reprogram_slots \
          ufshcd_piano_owner ufshcd_piano_link_off \
          dm_piano_pause dm_piano_idle dm_piano_release default_key_map \
          fscrypt_prepare_inline_crypt_key blk_crypto_reprogram_all_keys; do
    if ! grep -Eq " [tT] $fn$" "$symbols"; then
        echo "链接后的内核缺少 $fn" >&2
        exit 1
    fi
done
if grep -Eq $'\t(piano_|ufshcd_piano_|dm_piano_)' "$out/Module.symvers"; then
    echo '保护接口不能导出给模块。' >&2
    exit 1
fi
# init启动前注册窗口已经关闭。厂商模块加载成功不能替代内建授权驱动。
llvm-objdump -t "$out/vmlinux" > "$symbols"
if ! grep -Eq '[[:space:]]F[[:space:]]+\.init\.text[[:space:]]+[[:xdigit:]]+ piano_sleep_register$' "$symbols"; then
    echo '授权注册入口必须限于内核初始化阶段。' >&2
    exit 1
fi
uv run "$here/check-stock.py" "$modules" "$@" --gki-out "$out" \
    --abi "$src/android/abi_gki_aarch64.stg" --schema "$out/stg.proto"
