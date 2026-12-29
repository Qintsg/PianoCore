/* SPDX-License-Identifier: MIT
 * 项目 PianoCore
 * 文件 storage-report.c
 * 作者 Codex
 * 日期 2026-12-29
 * 分开报告F2FS内核能力、/data卷特性和挂载选项，不输出设备名和完整参数。
 */
#define _GNU_SOURCE
#include <limits.h>
#include <linux/magic.h>
#include <mntent.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/vfs.h>

/* 仅接受内核属性规定的完整值，缺少节点或无法读取时不推断功能关闭。 */
static const char *feature(const char *path)
{
    FILE *stream = fopen(path, "re");
    if (!stream)
        return "不可读取";

    char buf[32];
    size_t n = fread(buf, 1, sizeof(buf), stream);
    bool complete = feof(stream) && !ferror(stream);
    fclose(stream);
    if (!complete)
        return "无法确认";
    if (n == strlen("supported\n") && !memcmp(buf, "supported\n", n))
        return "supported";
    if (n == strlen("unsupported\n") && !memcmp(buf, "unsupported\n", n))
        return "unsupported";
    return "无法确认";
}

/* F2FS以块设备的内核名称注册卷目录。挂载源可能是别名，按设备号找对应卷。 */
static const char *data_feature(void)
{
    struct stat data;
    struct statfs fs;
    if (stat("/data", &data) || statfs("/data", &fs) || fs.f_type != F2FS_SUPER_MAGIC)
        return "无法确认";

    char node[PATH_MAX], resolved[PATH_MAX];
    int n = snprintf(node, sizeof(node), "/sys/dev/block/%u:%u",
                     major(data.st_dev), minor(data.st_dev));
    if (n < 0 || (size_t)n >= sizeof(node) || !realpath(node, resolved))
        return "无法确认";
    const char *device = strrchr(resolved, '/');
    if (!device || !device[1])
        return "无法确认";
    n = snprintf(node, sizeof(node), "/sys/fs/f2fs/%s/feature_list/hybrid", device + 1);
    if (n < 0 || (size_t)n >= sizeof(node))
        return "无法确认";
    return feature(node);
}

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
    bool f2fs = false, mifs = false, hybrid = false, truncated = false;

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
        mifs = strcmp(entry.mnt_type, "mifs") == 0;
        hybrid = hasmntopt(&entry, "hybrid") != NULL;
    }
    bool complete = feof(mounts) && !ferror(mounts);
    endmntent(mounts);
    if (!complete) {
        fputs("挂载表读取不完整\n", stderr);
        return 1;
    }
    printf("F2FS内核特性hybrid %s\n", feature("/sys/fs/f2fs/features/hybrid"));
    if (count != 1 || truncated) {
        puts("未确认唯一完整的/data挂载记录，无法判断卷特性和挂载选项");
        return 0;
    }
    if (!f2fs) {
        puts(mifs ? "/data挂载为MIFS，跳过F2FS卷检查" : "/data使用其他文件系统，跳过F2FS卷检查");
        return 0;
    }
    printf("/data的F2FS卷特性hybrid %s\n", data_feature());
    puts(hybrid ? "/data的F2FS挂载记录含hybrid选项" : "/data的F2FS挂载记录未显示hybrid选项");
    return 0;
}
