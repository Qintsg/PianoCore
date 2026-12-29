// SPDX-License-Identifier: MIT
// 项目 PianoCore
// 文件 SwipeTest.java
// 作者 Codex
// 日期 2026-12-29
// 验证手势方向锁定、回拉、斜滑和松开条件，不启动Android组件。

package io.github.qintsg.pianopower;

import static io.github.qintsg.pianopower.Swipe.Axis.*;

public final class SwipeTest {
    public static void main(String[] args) {
        for (int scale = 1; scale <= 4; ++scale) {
            int slop = 8 * scale;
            int end = 120 * scale;
            int radius = 30 * scale;
            for (int sign : new int[]{-1, 1}) {
                Swipe.Axis choice = sign < 0 ? LEFT : RIGHT;
                int edge = end * sign;
                Swipe tap = new Swipe(slop, end, radius);
                assert tap.move(slop - 1, 0) == WAIT;
                assert tap.end(edge, 0) == CANCELLED;
                assert new Swipe(slop, end, radius).end(edge, 0) == CANCELLED;
                assert new Swipe(slop, end, radius).end(0, edge) == SYSTEM;
                assert new Swipe(slop, end, radius).end(slop - 1, 0) == SYSTEM;
                Swipe vertical = new Swipe(slop, end, radius);
                assert vertical.move(slop, sign * slop) == SYSTEM;
                assert vertical.move(edge, 0) == SYSTEM;
                assert vertical.end(edge, 0) == CANCELLED;
                Swipe valid = new Swipe(slop, end, radius);
                assert valid.move(edge - sign, 0) == choice && !valid.armed();
                assert valid.move(edge, 0) == choice && valid.armed();
                assert valid.end(edge, 0) == choice;
                assert valid.end(edge, 0) == CANCELLED;
                Swipe drift = new Swipe(slop, end, radius);
                assert drift.move(edge, 0) == choice;
                assert drift.end(edge, radius + 1) == CANCELLED;
                Swipe reverse = new Swipe(slop, end, radius);
                assert reverse.move(edge, 0) == choice;
                assert reverse.move(-edge, 0) == CANCELLED;
                assert reverse.end(edge, 0) == CANCELLED;
                Swipe back = new Swipe(slop, end, radius);
                assert back.move(edge, 0) == choice;
                assert back.end(0, 0) == CANCELLED;
                Swipe shortMove = new Swipe(slop, end, radius);
                assert shortMove.move(slop * sign, 0) == choice;
                assert shortMove.end(edge, 0) == CANCELLED;
            }
        }
        System.out.println("四组尺寸的方向、边界、斜滑、反向和回拉均符合预期。");
    }
}
