#!/usr/bin/env bash
# 项目 PianoSwitch
# 文件 audit-storage-policy.sh
# 作者 Codex
# 日期 2026-12-28
# 查询离线原厂策略中存储密钥转换和KeyMint服务发现权限。
set -euo pipefail
[[ $EUID != 0 && $# == 1 && -f $1 ]] || {
    echo '请用普通用户运行 bash audit-storage-policy.sh precompiled_sepolicy' >&2
    exit 2
}
policy=$(realpath -e "$1")
echo '原厂策略中授权存储封装转换的规则'
sesearch -A -c keystore2_key -p convert_storage_key_to_ephemeral "$policy"
for domain in init vold keystore; do
    echo "$domain 对vold_key的授权及KeyMint服务发现规则"
    sesearch -A -s "$domain" -t vold_key -c keystore2_key \
        -p convert_storage_key_to_ephemeral "$policy"
    sesearch -A -s "$domain" -t hal_keymint_service -c service_manager -p find "$policy"
done
echo '离线规则不能确认本次启动使用的策略和安全固件实际授权结果。'
