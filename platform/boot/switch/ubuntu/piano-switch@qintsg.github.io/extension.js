// SPDX-License-Identifier: MIT
// 项目 PianoCore
// 文件 extension.js
// 作者 Codex
// 日期 2026-12-29
// 在已有电源操作组中显示切换入口，保留桌面启动器的确认和权限检查。

import GioUnix from 'gi://GioUnix';
import GLib from 'gi://GLib';
import GObject from 'gi://GObject';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as SystemActions from 'resource:///org/gnome/shell/misc/systemActions.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';

export default class PianoPowerMenu extends Extension {
    /**
     * 快捷设置异步创建各指示器，首次展开时已能取得电源菜单。
     *
     * :returns: 无。
     */
    enable() {
        this._quick = Main.panel.statusArea.quickSettings;
        this._openId = this._quick.menu.connect('open-state-changed', (_menu, open) => {
            if (open && !this._item)
                this._addAction();
        });
    }

    /**
     * 使用本机桌面入口并跟随系统重启权限，保留其他扩展的顺序。
     *
     * :returns: 无。
     */
    _addAction() {
        const menu = this._quick._system?.quickSettingsItems[0]?.menu;
        if (!menu)
            return;

        const separator = menu._getMenuItems().findIndex(
            item => item instanceof PopupMenu.PopupSeparatorMenuItem);
        if (separator < 0)
            return;

        const path = GLib.build_filenamev([GLib.get_user_data_dir(), 'applications',
            'piano-switch-to-android.desktop']);
        const app = GioUnix.DesktopAppInfo.new_from_filename(path);
        if (app?.get_commandline() !== '/usr/local/lib/piano-switch/cold-launch.sh')
            throw new Error('未找到PianoSwitch切换入口。');

        const actions = SystemActions.getDefault();
        this._item = new PopupMenu.PopupMenuItem(`${app.get_name()}…`);
        this._binding = actions.bind_property('can-restart', this._item,
            'visible', GObject.BindingFlags.SYNC_CREATE);
        this._item.connect('activate', () => {
            Main.panel.closeQuickSettings();
            if (!actions.canRestart || Main.sessionMode.isLocked)
                return;
            Main.overview.hide();
            app.launch([], global.create_app_launch_context(0, -1));
        });
        menu.addMenuItem(this._item, separator);
    }

    /**
     * 退出用户会话或关闭扩展时撤销本扩展的所有界面和绑定。
     *
     * :returns: 无。
     */
    disable() {
        this._quick.menu.disconnect(this._openId);
        this._quick = null;
        this._binding?.unbind();
        this._binding = null;
        this._item?.destroy();
        this._item = null;
    }
}
