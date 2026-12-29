#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 audit-hwkm.sh
# 作者 Codex
# 日期 2026-12-29
# 只读关联本次Ubuntu启动的UFS、ICE和公开能力日志，不申请或处理密钥。
set -euo pipefail
export LC_ALL=C
shopt -s nullglob
repo=$(cd "$(dirname "$0")/../../../.." && pwd -P)
release=$(uname -r)
source_commit=e87020348141086978e542fcd9661fbf4359e82a

if ! jq -e --arg version "$release" --arg commit "$source_commit" \
    '[.releases[] | select(.kernel_release == $version) | .kernel_commit] == [$commit]' \
    "$repo/kernel/abi.json" >/dev/null; then
    echo '当前内核不在已核对的ICE日志版本内。' >&2
    exit 1
fi

links=(/sys/bus/platform/drivers/ufshcd-qcom/*/supplier:platform:*.crypto)
if [[ ${#links[@]} != 1 ]]; then
    echo '无法确认唯一的UFS加密引擎。' >&2
    exit 1
fi
link=${links[0]}
host=$(realpath -e "${link%/*}")
ice=$(realpath -e "$link/supplier")
name=${ice##*/}
disk=$(realpath -e /sys/block/sda/device)
if [[ $disk != "$host/"* || ! /sys/bus/platform/drivers/qcom-ice/$name -ef $ice ||
      $(<"$link/status") != active ]]; then
    echo '无法确认sda与当前ICE驱动的关联。' >&2
    exit 1
fi

# 该版本只有在四项SCM能力查询都成功后才会打印下面两种模式之一。
mode=$(journalctl --no-pager -k -b "_KERNEL_DEVICE=+platform:$name" -o json |
    jq -ser --arg prefix "qcom-ice $name: " '
        [.[] | select(._KERNEL_SUBSYSTEM == "platform") | .MESSAGE
            | strings | select(startswith($prefix)) | ltrimstr($prefix)] as $lines
        | [$lines[] | select(startswith("QC Hardware Key Manager (HWKM) version "))] as $hwkm
        | [$lines[] | select(contains("Supporting ") or contains("Ignoring qcom_ice."))] as $mode
        | if $hwkm != ["QC Hardware Key Manager (HWKM) version v2"] then
              error("未找到唯一的HWKM v2记录")
          elif $mode == ["Not using HWKM. Supporting raw keys only."] then "raw_keys"
          elif $mode == ["Using HWKM. Supporting wrapped keys only."] then "hw_wrapped_keys"
          else error("ICE日志无法确认完整的SCM能力检查") end')

queue=/sys/block/sda/queue/crypto
slots=$(<"$queue/num_keyslots")
if [[ ! $slots =~ ^[1-9][0-9]*$ || ! -r $queue/$mode ||
      $(<"$queue/$mode") != supported ||
      ( -e $queue/raw_keys && -e $queue/hw_wrapped_keys ) ]]; then
    echo '当前队列与本次启动的ICE模式不一致。' >&2
    exit 1
fi
printf 'Ubuntu %s，HWKM v2，SCM报告支持四项封装密钥操作。\n' "$release"
printf 'sda当前模式 %s，硬件槽数 %s。未执行密钥操作或休眠授权。\n' "$mode" "$slots"
