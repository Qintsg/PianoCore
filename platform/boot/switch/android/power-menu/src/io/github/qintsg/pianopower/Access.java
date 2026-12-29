// SPDX-License-Identifier: MIT
// 项目 PianoCore
// 文件 Access.java
// 作者 Codex
// 日期 2026-12-29
// 仅在本机主用户已解锁时提供横向操作。

package io.github.qintsg.pianopower;

import android.app.KeyguardManager;
import android.content.Context;
import android.os.Build;
import android.os.UserManager;

final class Access {
    private Access() {}

    static boolean allowed(Context context) {
        if (!"piano".equals(Build.DEVICE))
            return false;
        KeyguardManager keys = context.getSystemService(KeyguardManager.class);
        UserManager users = context.getSystemService(UserManager.class);
        return keys != null && users != null && users.isSystemUser()
                && !keys.isKeyguardLocked() && !keys.isDeviceLocked();
    }
}
