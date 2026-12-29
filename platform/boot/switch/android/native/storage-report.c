/* SPDX-License-Identifier: MIT
 * 项目 PianoCore
 * 文件 storage-report.c
 * 作者 Codex
 * 日期 2026-12-29
 * 只报告当前命名空间中/data公开的挂载特征，不输出设备名和完整参数。
 */
#define _GNU_SOURCE
#include <mntent.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    FILE *mounts = setmntent("/proc/self/mounts", "r");
    if (!mounts) {
        perror("读取挂载表");
        return 1;
    }

    struct mntent entry;
    char buffer[BUFSIZ];
    unsigned int count = 0;
    bool f2fs = false, hybrid = false, truncated = false;

    for (;;) {
        /* glibc在超长记录上可能只返回前半段。缓冲区用尽时不解释选项。 */
        buffer[sizeof(buffer) - 1] = 1;
        if (!getmntent_r(mounts, &entry, buffer, sizeof(buffer)))
            break;
        if (buffer[sizeof(buffer) - 1] == 0) {
            truncated = true;
            continue;
        }
        if (strcmp(entry.mnt_dir, "/data") != 0)
            continue;
        count++;
        f2fs = strcmp(entry.mnt_type, "f2fs") == 0;
        hybrid = hasmntopt(&entry, "hybrid") != NULL;
    }
    bool complete = feof(mounts) && !ferror(mounts);
    endmntent(mounts);
    if (!complete) {
        fputs("挂载表读取不完整\n", stderr);
        return 1;
    }
    if (count != 1 || truncated || !f2fs)
        puts("未确认唯一完整的/data F2FS挂载记录，无法判断hybrid选项");
    else if (hybrid)
        puts("/data的F2FS挂载记录含hybrid选项");
    else
        puts("/data的F2FS挂载记录未显示hybrid选项");
    return 0;
}
