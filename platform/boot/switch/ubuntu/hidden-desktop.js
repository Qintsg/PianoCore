#!/usr/bin/env -S gjs -m
// SPDX-License-Identifier: MIT
// 项目 PianoCore
// 文件 hidden-desktop.js
// 作者 Codex
// 日期 2026-12-29
// 隐藏应用列表图标，保留用户级桌面ID对同名系统入口的遮盖。

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import System from 'system';

/**
 * 从原始桌面文件生成仅增加NoDisplay的版本。
 *
 * :param path: 已核实的Cold桌面文件。
 * :returns: 新文件的UTF-8内容。
 */
export function hiddenDesktop(path) {
    const key = new GLib.KeyFile();
    key.load_from_file(path,
        GLib.KeyFileFlags.KEEP_COMMENTS | GLib.KeyFileFlags.KEEP_TRANSLATIONS);
    key.set_boolean('Desktop Entry', 'NoDisplay', true);
    return key.to_data()[0];
}

if (Gio.File.new_for_commandline_arg(System.programInvocationName).get_uri() === import.meta.url) {
    if (ARGV.length !== 2)
        throw new Error('需要输入和输出桌面文件路径。');
    GLib.file_set_contents(ARGV[1], hiddenDesktop(ARGV[0]));
}
