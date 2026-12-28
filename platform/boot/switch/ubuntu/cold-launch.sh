#!/bin/sh
# 项目 PianoSwitch
# 文件 cold-launch.sh
# 作者 Codex
# 日期 2026-12-28
# 由桌面显式确认保存工作后请求正常重启。
set -eu
export PATH=/usr/bin:/bin
helper=/usr/local/lib/piano-switch/cold-hyperos.sh
if [ "$#" = 1 ] && [ "$1" = check ]; then
    request=check
elif [ "$#" = 0 ]; then
    zenity --question --default-cancel --title='切换到HyperOS' \
        --text='将关闭Ubuntu并重新启动。请先保存工作，打开的应用不会保留。' \
        --ok-label='重启到HyperOS' --cancel-label='取消' || exit 0
    request=reboot-hyperos
else
    exit 2
fi
if result=$(pkexec "$helper" "$request" 2>&1); then
    if [ "$request" = check ]; then
        zenity --info --no-markup --title='切换检查' --text="$result"
    fi
else
    rc=$?
    [ "$rc" -ne 126 ] || exit 0
    zenity --error --no-markup --title='切换已停止' --text="${result:-未取得管理员权限。}"
    exit "$rc"
fi
