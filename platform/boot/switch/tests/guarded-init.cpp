/* SPDX-License-Identifier: MIT
 * 项目 PianoCore
 * 文件 guarded-init.cpp
 * 作者 Codex
 * 日期 2026-12-28
 * 在普通用户进程验证早期恢复入口的进程限制。
 */
#include "piano_device.h"

int main() {
    if (getpid() == 1 || geteuid() == 0) return 2;
    return piano::ResumeBeforeMount({}) ? 1 : 0;
}
