/*
 * 项目：小米平板8 Pro双系统维护
 * 文件：route-check.c
 * 作者：Codex
 * 日期：2026-12-27
 * 在Linux上用与EFI相同的代码检查从FAT文件读回的请求。
 */
#include <stdio.h>
#include "piano_route.h"

int main(void)
{
    unsigned char buf[9];
    size_t n = fread(buf, 1, sizeof(buf), stdin);
    if (ferror(stdin)) return 2;
    switch (piano_route_id(buf, n)) {
    case PIANO_UBUNTU: return puts("ubuntu") < 0 ? 2 : 0;
    case PIANO_HYPEROS: return puts("hyperos") < 0 ? 2 : 0;
    default: return 1;
    }
}
