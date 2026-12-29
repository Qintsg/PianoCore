// SPDX-License-Identifier: MIT
// 项目 PianoCore
// 文件 Swipe.java
// 作者 Codex
// 日期 2026-12-29
// 横向手势只在原厂滑块的拖动范围内生效，选定方向后不交叉触发。

package io.github.qintsg.pianopower;

final class Swipe {
    enum Axis { WAIT, SYSTEM, LEFT, RIGHT, CANCELLED }

    private final float slop;
    private final float travel;
    private final float radius;
    private Axis axis = Axis.WAIT;
    private boolean armed;

    Swipe(float slop, float travel, float radius) {
        if (!(travel > radius && radius > slop && slop > 0))
            throw new IllegalArgumentException("电源滑块尺寸不符合预期");
        this.slop = slop;
        this.travel = travel;
        this.radius = radius;
    }

    Axis move(float x, float y) {
        if (axis == Axis.WAIT && Math.max(Math.abs(x), Math.abs(y)) >= slop) {
            if (Math.abs(y) >= Math.abs(x))
                axis = Axis.SYSTEM;
            else
                axis = x < 0 ? Axis.LEFT : Axis.RIGHT;
        }
        if (axis == Axis.LEFT || axis == Axis.RIGHT) {
            float forward = axis == Axis.LEFT ? -x : x;
            if (!(Math.abs(y) <= radius && forward >= -slop))
                axis = Axis.CANCELLED;
            armed = axis != Axis.CANCELLED && forward >= travel;
        }
        return axis;
    }

    Axis end(float x, float y) {
        if (axis == Axis.WAIT && Math.max(Math.abs(x), Math.abs(y)) < slop)
            return Axis.SYSTEM;
        if (axis == Axis.WAIT && Math.abs(y) >= Math.abs(x))
            return Axis.SYSTEM;
        return release(x, y);
    }

    boolean armed() {
        return armed;
    }

    private Axis release(float x, float y) {
        boolean reached = armed;
        move(x, y);
        Axis result = reached && armed ? axis : Axis.CANCELLED;
        axis = Axis.CANCELLED;
        armed = false;
        return result;
    }
}
