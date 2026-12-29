// SPDX-License-Identifier: MIT
// 项目 PianoCore
// 文件 ConfirmActivity.java
// 作者 Codex
// 日期 2026-12-29
// 仅在用户确认后从本应用申请Root，系统界面进程不运行特权命令。

package io.github.qintsg.pianopower;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.os.Bundle;
import android.view.WindowManager;
import android.widget.Toast;

import java.io.IOException;
import java.io.InputStream;
import java.util.concurrent.atomic.AtomicBoolean;

public final class ConfirmActivity extends Activity
        implements DialogInterface.OnClickListener, DialogInterface.OnCancelListener, Runnable {
    // 固定命令不读取Intent参数。模块状态、菜单和存储维护均由Cold再次检查。
    private static final String ACTION =
            "cd /data/adb/modules/piano_switch_cold || exit 10; "
            + "test \"$(/system/bin/cmd activity get-current-user)\" = 0 || exit 11; "
            + "grep -Fxq id=piano_switch_cold module.prop && "
            + "grep -Eq '^version=(1\\.2|1\\.3)$' module.prop || exit 12; "
            + "exec /system/bin/sh ./action.sh";
    private static final AtomicBoolean RUNNING = new AtomicBoolean();
    private AlertDialog dialog;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (RUNNING.get() || !Access.allowed(this)) {
            finish();
            return;
        }
        dialog = new AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
                .setTitle("重启到Ubuntu？")
                .setMessage("将关闭HyperOS，打开的应用不会保留。请先保存工作。")
                .setNegativeButton("取消", this)
                .setPositiveButton("重启到Ubuntu", this)
                .setOnCancelListener(this)
                .create();
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.show();
        dialog.getButton(DialogInterface.BUTTON_POSITIVE).setFilterTouchesWhenObscured(true);
        dialog.getButton(DialogInterface.BUTTON_NEGATIVE).requestFocus();
    }

    @Override
    protected void onDestroy() {
        if (dialog != null)
            dialog.dismiss();
        super.onDestroy();
    }

    @Override
    public void onCancel(DialogInterface ignored) {
        finish();
    }

    @Override
    public void onClick(DialogInterface shown, int which) {
        if (shown != dialog || which != DialogInterface.BUTTON_POSITIVE
                || !Access.allowed(this) || !RUNNING.compareAndSet(false, true)) {
            finish();
            return;
        }
        new Thread(this, "PianoCold").start();
    }

    @Override
    public void run() {
        int status;
        Process child = null;
        try {
            child = new ProcessBuilder("su", "-c", ACTION).redirectErrorStream(true).start();
            try (InputStream output = child.getInputStream()) {
                byte[] buffer = new byte[1024];
                while (output.read(buffer) != -1) {
                    // 只消费输出，不将系统诊断写入日志或跨应用传递。
                }
            }
            status = child.waitFor();
        } catch (IOException error) {
            status = child == null ? -1 : -2;
        } catch (InterruptedException error) {
            Thread.currentThread().interrupt();
            status = -2;
        }
        final int result = status;
        runOnUiThread(new Runnable() {
            @Override
            public void run() {
                RUNNING.set(false);
                if (result != 0)
                    Toast.makeText(getApplicationContext(), reason(result), Toast.LENGTH_LONG).show();
                finish();
            }
        });
    }

    private static String reason(int status) {
        switch (status) {
        case 10:
        case 12:
            return "请先在SukiSU Nova中安装并启用匹配的PianoSwitch Cold。";
        case 11:
            return "请回到平板主用户后再切换。";
        case -1:
            return "无法启动su，请检查SukiSU Nova的运行状态。";
        case 1:
            return "切换命令未完成，请检查Cold模块状态和Root授权。";
        case -2:
        case 5:
            return "切换状态未确认，下次启动请在Visor中手动选择系统。";
        default:
            return "切换未完成，请在SukiSU Nova核对Cold模块状态。代码 " + status;
        }
    }
}
