// SPDX-License-Identifier: MIT
// 项目 PianoCore
// 文件 Guide.java
// 作者 Codex
// 日期 2026-12-29
// 按原厂滑块的实际坐标绘制方向提示，不遮挡或接收原有按钮事件。

package io.github.qintsg.pianopower;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.drawable.Drawable;
import android.view.View;

final class Guide extends Drawable {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final int[] xy = new int[2];
    private final View button;
    private final float textSize;
    private Swipe.Axis direction = Swipe.Axis.WAIT;
    private boolean armed;
    private int opacity = 255;
    private boolean shown;
    private int centerX;
    private int centerY;
    private int buttonWidth;

    Guide(View button) {
        this.button = button;
        paint.setTextAlign(Paint.Align.CENTER);
        textSize = 15 * button.getResources().getDisplayMetrics().scaledDensity;
    }

    void update(Swipe.Axis axis, boolean ready) {
        if (direction == axis && armed == ready)
            return;
        direction = axis;
        armed = ready;
        invalidateSelf();
    }

    private float width() {
        paint.setTextSize(textSize);
        return Math.max(paint.measureText("重启到Ubuntu"), paint.measureText("保留应用切换"))
                + textSize * 2;
    }

    // 原厂show初始隐藏滑块，稍后通过Handler显示。位置或可见性变化时再重绘。
    void refresh(int w, int h) {
        setBounds(0, 0, w, h);
        button.getLocationInWindow(xy);
        int buttonW = button.getWidth();
        int x = xy[0] + buttonW / 2;
        int y = xy[1] + button.getHeight() / 2;
        boolean visible = button.isShown() && button.getAlpha() > 0 && buttonW > 0
                && Math.min(xy[0], w - xy[0] - buttonW) >= width() + 2 * textSize
                && Math.min(y, h - y) >= 1.35f * textSize;
        if (visible == shown && x == centerX && y == centerY && buttonWidth == buttonW)
            return;
        centerX = x;
        centerY = y;
        buttonWidth = buttonW;
        shown = visible;
        invalidateSelf();
    }

    boolean fits() {
        return shown && button.isShown() && button.getAlpha() > 0;
    }

    @Override
    public void draw(Canvas canvas) {
        if (!fits() || direction == Swipe.Axis.SYSTEM || direction == Swipe.Axis.CANCELLED)
            return;
        float x = centerX;
        float y = centerY;
        float gap = buttonWidth / 2f + textSize;
        float width = width();
        drawChoice(canvas, x - gap - width / 2, y, width, true);
        drawChoice(canvas, x + gap + width / 2, y, width, false);
    }

    private void drawChoice(Canvas canvas, float x, float y, float width, boolean left) {
        boolean selected = direction == (left ? Swipe.Axis.LEFT : Swipe.Axis.RIGHT);
        float r = textSize * 1.35f;
        paint.setColor(left && selected && armed ? 0xff1268d9 : 0xb3303034);
        paint.setAlpha(paint.getAlpha() * opacity / 255);
        canvas.drawRoundRect(x - width / 2, y - r, x + width / 2, y + r, r, r, paint);
        paint.setColor(left ? Color.WHITE : 0xb3ffffff);
        paint.setAlpha(paint.getAlpha() * opacity / 255);
        paint.setTextSize(textSize);
        canvas.drawText(left ? "重启到Ubuntu" : "保留应用切换", x, y - textSize * 0.1f, paint);
        paint.setTextSize(textSize * 0.75f);
        String tip = left ? (selected && armed ? "松开确认" : "← 左滑") : "右滑 · 暂不可用";
        canvas.drawText(tip, x, y + textSize * 0.86f, paint);
    }

    @Override
    public void setAlpha(int alpha) {
        opacity = alpha;
        invalidateSelf();
    }

    @Override
    public void setColorFilter(ColorFilter filter) {
        paint.setColorFilter(filter);
        invalidateSelf();
    }

    @Override
    public int getOpacity() {
        return PixelFormat.TRANSLUCENT;
    }
}
