// SPDX-License-Identifier: MIT
// 项目 PianoCore
// 文件 SliderGesture.java
// 作者 Codex
// 日期 2026-12-29
// 手势在滑块中起始，纵向事件交回原厂监听器，横向只打开确认界面。

package io.github.qintsg.pianopower;

import android.app.Application;
import android.content.ActivityNotFoundException;
import android.content.ComponentName;
import android.content.Intent;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.ViewTreeObserver;
import android.view.accessibility.AccessibilityManager;
import android.widget.Toast;

import de.robv.android.xposed.XposedHelpers;

final class SliderGesture implements View.OnTouchListener, View.OnAttachStateChangeListener,
        ViewTreeObserver.OnPreDrawListener {
    private final Application app;
    private final View decor;
    private final View slider;
    private final View button;
    private final View.OnTouchListener original;
    private final Guide guide;
    private final int slop;
    private Swipe swipe;
    private MotionEvent down;

    SliderGesture(Application app, View decor, View slider, View button, View.OnTouchListener original) {
        this.app = app;
        this.decor = decor;
        this.slider = slider;
        this.button = button;
        this.original = original;
        guide = new Guide(button);
        slop = ViewConfiguration.get(app).getScaledTouchSlop();
    }

    boolean install() {
        AccessibilityManager accessibility = app.getSystemService(AccessibilityManager.class);
        if (accessibility == null || accessibility.isTouchExplorationEnabled())
            return false;
        button.addOnAttachStateChangeListener(this);
        if (button.isAttachedToWindow())
            onViewAttachedToWindow(button);
        return true;
    }

    @Override
    public void onViewAttachedToWindow(View view) {
        button.setOnTouchListener(this);
        decor.getViewTreeObserver().addOnPreDrawListener(this);
        decor.getOverlay().add(guide);
    }

    @Override
    public boolean onPreDraw() {
        guide.refresh(decor.getWidth(), decor.getHeight());
        return true;
    }

    @Override
    public void onViewDetachedFromWindow(View view) {
        reset();
        button.setOnTouchListener(original);
        button.removeOnAttachStateChangeListener(this);
        ViewTreeObserver observer = decor.getViewTreeObserver();
        if (observer.isAlive())
            observer.removeOnPreDrawListener(this);
        decor.getOverlay().remove(guide);
        PowerMenu.detached(button);
    }

    private void reset() {
        if (down != null)
            down.recycle();
        down = null;
        swipe = null;
        guide.update(Swipe.Axis.WAIT, false);
    }

    private boolean available() {
        return guide.fits() && Access.allowed(app)
                && !XposedHelpers.getBooleanField(slider, "mShutDownPasswordEnabled")
                && !XposedHelpers.getBooleanField(slider, "mIsAnimating");
    }

    private boolean dispatchOriginal(MotionEvent event) {
        int action = event.getActionMasked();
        boolean done = action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL;
        guide.update(done ? Swipe.Axis.WAIT : Swipe.Axis.SYSTEM, false);
        return original.onTouch(button, event);
    }

    @Override
    public boolean onTouch(View view, MotionEvent event) {
        int action = event.getActionMasked();
        boolean blocked = event.getPointerCount() != 1
                || (event.getFlags() & MotionEvent.FLAG_WINDOW_IS_OBSCURED) != 0;
        if (action == MotionEvent.ACTION_DOWN) {
            reset();
            float radius = button.getHeight() / 2f;
            float travel = XposedHelpers.getIntField(slider, "mSliderHeight") / 2f - radius;
            if (blocked || !available() || travel <= radius || radius <= slop || slop <= 0)
                return dispatchOriginal(event);
            // 原厂把CANCEL和UP交给同一关机逻辑，横滑绝不发送半截纵向手势。
            down = MotionEvent.obtain(event);
            swipe = new Swipe(slop, travel, radius);
            return true;
        }
        if (down == null)
            return dispatchOriginal(event);
        if (blocked || action == MotionEvent.ACTION_CANCEL)
            swipe = null;
        if (swipe == null) {
            if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL)
                reset();
            return true;
        }
        float dx = event.getRawX() - down.getRawX();
        float dy = event.getRawY() - down.getRawY();
        Swipe.Axis axis = action == MotionEvent.ACTION_UP ? swipe.end(dx, dy) : swipe.move(dx, dy);
        if (axis == Swipe.Axis.SYSTEM) {
            original.onTouch(button, down);
            reset();
            return dispatchOriginal(event);
        }
        guide.update(axis, swipe.armed());
        if (action == MotionEvent.ACTION_UP) {
            reset();
            if (available())
                choose(axis);
        }
        return true;
    }

    private void choose(Swipe.Axis choice) {
        if (choice == Swipe.Axis.RIGHT) {
            Toast.makeText(app, "保留应用切换尚未启用，当前系统将保持运行。", Toast.LENGTH_SHORT).show();
        } else if (choice == Swipe.Axis.LEFT) {
            Intent confirm = new Intent().setComponent(new ComponentName(
                    "io.github.qintsg.pianopower", "io.github.qintsg.pianopower.ConfirmActivity"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            try {
                app.startActivity(confirm);
            } catch (ActivityNotFoundException | SecurityException error) {
                Toast.makeText(app, "无法打开PianoCore确认窗口，已停止切换。", Toast.LENGTH_LONG).show();
                return;
            }
            XposedHelpers.callMethod(slider, "dismiss");
        }
    }
}
