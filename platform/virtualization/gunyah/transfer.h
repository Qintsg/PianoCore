/*
 * 描述：限定Piano引导阶段的设备树输入和输出。
 * 项目：Piano Gunyah
 * 文件：transfer.h
 * 作者：Codex
 * 日期：2026-12-27
 */
#ifndef PIANO_TRANSFER_H
#define PIANO_TRANSFER_H
#include <stddef.h>

#define PIANO_ABL_LIMIT (8U * 1024 * 1024)
#define PIANO_BASE_LIMIT (1024U * 1024)
#define PIANO_SPACE 8192U

/* 返回空指针代表成功。错误消息不包含当次资源值。 */
const char *piano_transfer(const void *abl, size_t available,
                           const void *linux_dtb, size_t size,
                           void *result, size_t capacity);
#endif
