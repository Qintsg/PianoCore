# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 Makefile
# 作者 Codex
# 日期 2026-12-28
# 在临时目录检查平台源码、桌面入口和设备规则，不安装服务或接触实机分区。
SHELL := /bin/bash
.SHELLFLAGS := -euo pipefail -c
.ONESHELL:
.PHONY: check

check:
	@umask 077
	work=$$(mktemp -d)
	trap 'rm -r -- "$$work"' EXIT
	$(MAKE) --no-print-directory -C boot/switch check BIN="$$work/bin"
	desktop-file-validate boot/switch/ubuntu/piano-switch-to-android.desktop
	systemd-analyze verify boot/switch/ubuntu/piano-cold-restore.service
	for file in kernel/android/*.sh virtualization/gunyah/*.sh storage/*/build-*.sh storage/resize-192/test-images.sh; do
		bash -n "$$file"
	done
	for file in virtualization/gunyah/piano-guest-check storage/offline-report/android/*.sh storage/resize-192/module/*.sh storage/resize-192/android-storage.sh; do
		sh -n "$$file"
	done
	patch --batch --fuzz=0 --output="$$work/piano-pen-radio" ../device/bluetooth/piano-pen-radio.py devices/input/pen-radio.patch
	PYTHONPYCACHEPREFIX="$$work/cache" /usr/bin/python3 -m py_compile "$$work/piano-pen-radio" boot/switch/tools/*.py kernel/android/*.py storage/resize-192/*.py virtualization/gunyah/*.py
	udevadm verify devices/input/*.rules
	echo 'PianoCore本地检查通过。'
