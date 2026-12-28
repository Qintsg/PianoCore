/* 项目：PianoSwitch
 * 文件：resolve.c
 * 作者：Codex
 * 日期：2026-12-28
 * 只读识别解锁后的恢复卷，将本次启动的设备号交给早期启动程序。
 */
#define _GNU_SOURCE
#include <blkid/blkid.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <unistd.h>
#include <uuid/uuid.h>

static void require(int ok, const char *reason) {
    if (!ok) {
        fprintf(stderr, "%s\n", reason);
        exit(2);
    }
}

static const char *field(blkid_probe probe, const char *name) {
    const char *value = NULL;
    require(blkid_probe_lookup_value(probe, name, &value, NULL) == 0 && value, name);
    return value;
}

int main(int argc, char **argv) {
    require(argc == 5, "resolve 系统 加密卷UUID 交换区UUID 映射设备");
    require(!strcmp(argv[1], "ubuntu") || !strcmp(argv[1], "hyperos"), "未知系统");
    uuid_t outer, inner, actual;
    require(!uuid_parse(argv[2], outer) && !uuid_parse(argv[3], inner) &&
            !uuid_is_null(outer) && !uuid_is_null(inner) && uuid_compare(outer, inner),
            "卷标识无效");
    struct stat st;
    int fd = open(argv[4], O_RDONLY | O_CLOEXEC | O_NONBLOCK);
    require(fd >= 0 && !fstat(fd, &st) && S_ISBLK(st.st_mode), "需要已解锁的块设备");
    unsigned int maj = major(st.st_rdev), min = minor(st.st_rdev);
    char path[128], dm[256], prefix[64];
    snprintf(path, sizeof path, "/sys/dev/block/%u:%u/dm/uuid", maj, min);
    FILE *file = fopen(path, "r");
    require(file && fgets(dm, sizeof dm, file), "无法读取映射标识");
    fclose(file);
    strcpy(prefix, "CRYPT-LUKS2-");
    for (size_t i = 0; i < sizeof outer; ++i)
        snprintf(prefix + 12 + 2*i, 4, "%02x-", outer[i]);
    require(!strncmp(dm, prefix, strlen(prefix)), "加密卷不匹配");
    blkid_probe p = blkid_new_probe();
    require(p && !blkid_probe_set_device(p, fd, 0, 0) &&
            !blkid_probe_enable_partitions(p, 1) &&
            !blkid_probe_enable_superblocks(p, 1) &&
            !blkid_probe_set_superblocks_flags(p, BLKID_SUBLKS_LABEL |
                BLKID_SUBLKS_UUID | BLKID_SUBLKS_TYPE | BLKID_SUBLKS_VERSION) &&
            !blkid_do_safeprobe(p) && !blkid_probe_has_value(p, "PTTYPE"), "签名不明确");
    require(!strcmp(field(p, "LABEL"), argv[1]), "系统标签不匹配");
    require(!uuid_parse(field(p, "UUID"), actual) && !uuid_compare(inner, actual),
            "交换区身份不符");
    const char *type = field(p, "TYPE");
    if (!strcmp(type, "swap")) {
        require(!strcmp(field(p, "VERSION"), "1"), "交换区版本不符");
        puts("cold");
    } else {
        require(!strcmp(type, "swsuspend") && !strcmp(field(p, "VERSION"), "s1suspend"),
                "无法确认内核休眠格式");
        printf("%u:%u\n", maj, min);
    }
    blkid_free_probe(p);
    close(fd);
    return 0;
}
