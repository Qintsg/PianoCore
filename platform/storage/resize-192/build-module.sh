#!/usr/bin/env bash
# 项目：小米平板8 Pro双系统维护
# 文件：build-module.sh
# 作者：Codex
# 日期：2026-12-27
# 从本机已核对来源的SunUEFI工具打包SukiSU Nova模块，只收录指定文件。

set -euo pipefail
umask 077
[[ $EUID != 0 ]] || { echo '请用普通用户构建。' >&2; exit 1; }
base=$(cd -- "$(dirname -- "$0")" && pwd -P)
src=$base/module
tools=$base/private/sunuefi-tools
name=Piano-Storage-Prep-v1.0.zip
work=$(mktemp -d "$base/private/module.XXXXXXXX")
trap 'cd "$base" && rm -r -- "$work"' EXIT

# 只从源文件读取容量常量，构建过程不调用Android检查。
# shellcheck source=module/checks.sh
. "$src/checks.sh"
(( piano_target - piano_current == 64 * 1024 ** 3 ))
mkdir -p "$work/package"/{entry,bin,licenses}
cd "$work/package"
install -m 0644 "$src"/{module.prop,NOTICE.txt,checks.sh} .
install -m 0755 "$src"/{customize.sh,action.sh} .
install -m 0755 "$tools/bin"/{piano-resize-f2fs,fsck.f2fs,resize.f2fs} bin/
install -m 0644 "$tools/initrc/storage.rc" entry/
install -m 0644 "$tools/LICENSE.md" "$tools/licenses"/{COPYING.f2fs-tools,COPYING.libmd,libblkid1.copyright,libuuid1.copyright,libc6.copyright,f2fs-tools-build.json} licenses/
touch skip_mount
# 使用固定版本的check-grow输出格式。完整比对，防止把部分扩容误报为足额。
jq -cn --argjson bytes "$piano_target" \
    '{operation:"f2fs-check-grow",read_only:true,existing_layout_covers_target:true,target_userdata_bytes:$bytes,target_f2fs_bytes:$bytes}' > expected-plan.json

zip -qX -9 "$work/$name" module.prop skip_mount customize.sh checks.sh action.sh \
    NOTICE.txt expected-plan.json entry/storage.rc bin/* licenses/*
busybox unzip -q "$work/$name" -d "$work/extracted"
diff -qr . "$work/extracted"
mv "$work/$name" "$base/private/$name"
printf '%s\n' "private/$name"
