/* SPDX-License-Identifier: BSD-2-Clause
 * 项目：小米平板8 Pro双系统维护
 * 文件：piano_route.h
 * 作者：Codex
 * 日期：2026-12-27
 * 仅接受两个固定的一次性启动请求，不允许路径、命令行或附加参数。
 */
#ifndef PIANO_ROUTE_H
#define PIANO_ROUTE_H

enum piano_route { PIANO_NONE, PIANO_UBUNTU, PIANO_HYPEROS };

/* 请求文件为一个完整的ASCII启动项标识，末尾只有一个换行。 */
static enum piano_route piano_route_id(const unsigned char *data, unsigned long size)
{
    static const char ubuntu[] = "ubuntu\n";
    static const char hyperos[] = "hyperos\n";
    const char *expected;
    enum piano_route route;
    if (size == sizeof(ubuntu) - 1) {
        expected = ubuntu;
        route = PIANO_UBUNTU;
    } else if (size == sizeof(hyperos) - 1) {
        expected = hyperos;
        route = PIANO_HYPEROS;
    } else {
        return PIANO_NONE;
    }
    for (unsigned long i = 0; i < size; ++i)
        if (data[i] != (unsigned char)expected[i]) return PIANO_NONE;
    return route;
}
#endif
