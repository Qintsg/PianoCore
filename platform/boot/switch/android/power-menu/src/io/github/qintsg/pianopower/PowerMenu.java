// SPDX-License-Identifier: MIT
// 项目 PianoCore
// 文件 PowerMenu.java
// 作者 Codex
// 日期 2026-12-29
// 只为系统界面进程内的小米电源插件补充横向手势。

package io.github.qintsg.pianopower;

import android.app.AndroidAppHelper;
import android.app.Application;
import android.os.Build;
import android.view.View;
import android.view.Window;

import de.robv.android.xposed.IXposedHookLoadPackage;
import de.robv.android.xposed.XC_MethodHook;
import de.robv.android.xposed.XposedHelpers;
import de.robv.android.xposed.callbacks.XC_LoadPackage;

public final class PowerMenu implements IXposedHookLoadPackage {
    private static final String HOST = "com.android.systemui";
    private static final String PLUGIN = "miui.systemui.globalactions.GlobalActionsPlugin";
    private static final String UI = "com.android.systemui.miui.globalactions.";
    private static final String MARK = "io.github.qintsg.pianopower.attached";

    @Override
    public void handleLoadPackage(XC_LoadPackage.LoadPackageParam app) {
        if (!"piano".equals(Build.DEVICE) || !HOST.equals(app.packageName)
                || !HOST.equals(app.processName))
            return;

        // HyperOS通过独立ClassLoader加载电源组件，SystemUI自身不包含SliderView。
        XposedHelpers.findAndHookMethod("com.android.systemui.shared.plugins.PluginInstance",
                app.classLoader, "loadPlugin", new XC_MethodHook() {
                    @Override
                    protected void afterHookedMethod(MethodHookParam param) {
                        if (param.hasThrowable())
                            return;
                        Object plugin = XposedHelpers.callMethod(param.thisObject, "getPlugin");
                        if (plugin != null && PLUGIN.equals(plugin.getClass().getName()))
                            register(plugin.getClass().getClassLoader());
                    }
                });
    }

    private static synchronized void register(ClassLoader loader) {
        Class<?> slider = XposedHelpers.findClass(UI + "SliderView", loader);
        if (XposedHelpers.getAdditionalInstanceField(slider, MARK) != null)
            return;
        // 接管触摸前一次核对后续回调依赖，插件接口变动时保留原厂监听器。
        if (XposedHelpers.findField(slider, "mSliderHeight").getType() != int.class
                || XposedHelpers.findField(slider, "mIsAnimating").getType() != boolean.class
                || XposedHelpers.findField(slider, "mShutDownPasswordEnabled").getType() != boolean.class
                || XposedHelpers.findMethodExact(slider, "dismiss").getReturnType() != void.class)
            return;
        XposedHelpers.findAndHookMethod(slider, "show", Window.class, new XC_MethodHook() {
            @Override
            protected void afterHookedMethod(MethodHookParam param) {
                if (!param.hasThrowable())
                    attach((View) param.thisObject, (Window) param.args[0]);
            }
        });
        XposedHelpers.setAdditionalInstanceField(slider, MARK, Boolean.TRUE);
    }

    private static void attach(View slider, Window window) {
        Application app = AndroidAppHelper.currentApplication();
        if (app == null || !Access.allowed(app) || window == null
                || XposedHelpers.getBooleanField(slider, "mShutDownPasswordEnabled"))
            return;
        Object element = XposedHelpers.getObjectField(slider, "mDragButtonElement");
        View button = (View) XposedHelpers.getObjectField(element, "mView");
        if (!button.getClass().getName().equals(UI + "DragButton")
                || XposedHelpers.getAdditionalInstanceField(button, MARK) != null)
            return;
        View.OnTouchListener original = (View.OnTouchListener) XposedHelpers.getObjectField(
                slider, "mDragButtonTouchListener");
        if (original == null)
            return;
        SliderGesture gesture = new SliderGesture(app, window.getDecorView(), slider, button, original);
        if (gesture.install())
            XposedHelpers.setAdditionalInstanceField(button, MARK, Boolean.TRUE);
    }

    static void detached(View button) {
        XposedHelpers.removeAdditionalInstanceField(button, MARK);
    }
}
