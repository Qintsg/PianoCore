#!/usr/bin/env -S gjs -m
// SPDX-License-Identifier: MIT
// 项目 PianoCore
// 文件 install-power-menu.js
// 作者 Codex
// 日期 2026-12-29
// 将当前用户的PianoSwitch入口从应用列表移入GNOME Shell电源菜单。

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import {hiddenDesktop} from './hidden-desktop.js';

const source = Gio.File.new_for_uri(import.meta.url).get_parent();
const uuid = 'piano-switch@qintsg.github.io';
const data = Gio.File.new_for_path(GLib.get_user_data_dir());
const extensions = data.resolve_relative_path('gnome-shell/extensions');
const target = extensions.get_child(uuid);
const name = 'piano-switch-to-android.desktop';
const app = data.resolve_relative_path(`applications/${name}`);
const settings = new Gio.Settings({schema_id: 'org.gnome.shell'});

/**
 * 只有项目已安装的原文件可以移动，其他用户修改保留在原位。
 *
 * :param actual: 待检查的文件。
 * :param expected: 本次安装使用的参考文件。
 * :returns: 无。
 */
function verify(actual, expected) {
    if (actual.query_file_type(Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, null) !==
        Gio.FileType.REGULAR || !actual.load_bytes(null)[0].equal(expected.load_bytes(null)[0]))
        throw new Error(`文件不匹配，保留现状：${actual.get_basename()}`);
}

const version = Gio.DBus.session.call_sync('org.gnome.Shell.Extensions',
    '/org/gnome/Shell/Extensions', 'org.freedesktop.DBus.Properties', 'Get',
    new GLib.Variant('(ss)', ['org.gnome.Shell.Extensions', 'ShellVersion']),
    null, Gio.DBusCallFlags.NONE, -1, null).get_child_value(0).get_variant().unpack();
if (version.split('.')[0] !== '50' || settings.get_boolean('disable-user-extensions') ||
    !settings.get_boolean('allow-extension-installation') ||
    settings.get_strv('disabled-extensions').includes(uuid))
    throw new Error('需要GNOME Shell 50和已允许的用户扩展。');

verify(Gio.File.new_for_path('/usr/local/lib/piano-switch/cold-launch.sh'),
    source.get_child('cold-launch.sh'));
const original = source.get_child(name);
const hidden = new GLib.Bytes(new TextEncoder().encode(hiddenDesktop(original.get_path())));
if (app.query_file_type(Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, null) !== Gio.FileType.REGULAR)
    throw new Error('请先安装Cold桌面入口。');
const [before, etag] = app.load_bytes(null);
if (!before.equal(hidden))
    verify(app, original);
const files = ['metadata.json', 'extension.js'];
const src = source.get_child(uuid);
if (!extensions.query_exists(null))
    extensions.make_directory_with_parents(null);
if (!target.query_exists(null))
    target.make_directory(null);
if (target.query_file_type(Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, null) !== Gio.FileType.DIRECTORY)
    throw new Error('扩展路径不是普通目录。');
for (const filename of files) {
    const dest = target.get_child(filename);
    if (!dest.query_exists(null))
        src.get_child(filename).copy(dest, Gio.FileCopyFlags.NONE, null, null);
    verify(dest, src.get_child(filename));
}

const enabled = settings.get_strv('enabled-extensions');
if (!enabled.includes(uuid) &&
    !settings.set_strv('enabled-extensions', [...enabled, uuid]))
    throw new Error('无法启用电源菜单扩展。');
Gio.Settings.sync();
if (!settings.get_strv('enabled-extensions').includes(uuid))
    throw new Error('GNOME未保留扩展设置。');
if (!before.equal(hidden))
    app.replace_contents(hidden.get_data(), etag, false, Gio.FileCreateFlags.REPLACE_DESTINATION, null);
if (!app.load_bytes(null)[0].equal(hidden))
    throw new Error('桌面入口未能隐藏。');
print('已将切换入口移至电源菜单。首次安装后请在下次登录使用。');
