#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 test-cold-session.sh
# 作者 Codex
# 日期 2026-12-29
# 在已安装Cold的Ubuntu桌面验证当前用户和真实关机阻止项，仅运行只读检查。
set -euo pipefail
[[ $EUID == 0 && $# == 0 ]]
helper=/usr/local/lib/piano-switch/cold-hyperos.sh
"$helper" check
if result=$(systemd-inhibit --what=shutdown --mode=block --who=PianoCore \
        --why='验证切换器的关机保护' "$helper" check 2>&1); then
    echo '关机被阻止时切换器仍通过了预检。' >&2
    exit 1
fi
grep -Fq '重启预检未通过' <<<"$result" || { echo "$result" >&2; exit 1; }
"$helper" check
echo '当前用户可通过预检，关机阻止项生效期间预检会停止。'
