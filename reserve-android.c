/* 项目：PianoSwitch
 * 文件：reserve-android.c
 * 作者：Codex
 * 日期：2026-12-28
 * 在私有F2FS目录内原子预留16GiB，检查固定状态与范围，不导出物理地址。
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/f2fs.h>
#include <linux/fiemap.h>
#include <linux/fs.h>
#include <linux/magic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/vfs.h>
#include <unistd.h>

#define GIB (1ULL << 30)
#define CAP (16 * GIB)
static void need(int ok, const char *what) {
    if (!ok) {
        fprintf(stderr, "停止：%s\n", what);
        exit(2);
    }
}

static unsigned inspect_ranges(int fd, unsigned long long bytes);

static void check(int fd) {
    struct stat st;
    int flags = 0;
    __u32 moves = 0;
    need(!fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_uid == 0 &&
         (st.st_mode & 07777) == 0600 && st.st_nlink <= 1 &&
         st.st_size == CAP && st.st_blocks >= (long long)(CAP / 512), "文件分配或权限异常");
    need(!ioctl(fd, FS_IOC_GETFLAGS, &flags) && (flags & FS_NOCOW_FL) &&
         !(flags & (FS_ENCRYPT_FL | FS_COMPR_FL)), "不满足固定文件条件");
    need(!ioctl(fd, F2FS_IOC_GET_PIN_FILE, &moves) && !moves, "文件曾发生移动或无法查询");
    unsigned count = inspect_ranges(fd, CAP);
    fprintf(stderr, "固定文件16GiB，范围数 %u，移动计数 %u\n", count, moves);
}

static unsigned inspect_ranges(int fd, unsigned long long bytes) {
#ifdef PIANO_LOOP_LAB
    struct stat source;
    need(!fstat(fd, &source) && major(source.st_dev) == 7, "拒绝非回环文件");
#endif
    struct fiemap *map = calloc(1, sizeof(*map) + 256 * sizeof(struct fiemap_extent));
    need(map != NULL, "内存不足");
    unsigned long long pos = 0;
    unsigned count = 0;
    while (pos < bytes) {
        memset(map, 0, sizeof(*map));
        map->fm_start = pos;
        map->fm_length = bytes - pos;
        map->fm_extent_count = 256;
        map->fm_flags = FIEMAP_FLAG_SYNC;
        need(!ioctl(fd, FS_IOC_FIEMAP, map) && map->fm_mapped_extents, "无法读取完整范围");
        for (unsigned i = 0; i < map->fm_mapped_extents; ++i) {
            const struct fiemap_extent *e = &map->fm_extents[i];
            const unsigned allowed = FIEMAP_EXTENT_LAST | FIEMAP_EXTENT_MERGED;
            if (e->fe_flags & ~allowed)
                fprintf(stderr, "范围标志 0x%x\n", e->fe_flags);
            need(e->fe_logical == pos && e->fe_length && e->fe_length <= bytes - pos &&
                 !(e->fe_flags & ~allowed) && e->fe_physical &&
                 !((e->fe_physical | e->fe_length) % 4096), "存在空洞、未初始化或不支持的范围");
            pos += e->fe_length;
#ifdef PIANO_LOOP_LAB
            /* 实验构建仅对临时回环卷中的固定文件生成范围。 */
            printf("[%llu,%llu,%llu]\n", (unsigned long long)e->fe_logical / 512,
                   (unsigned long long)e->fe_length / 512,
                   (unsigned long long)e->fe_physical / 512);
#endif
            ++count;
        }
    }
    free(map);
    return count;
}

int main(int argc, char **argv) {
    need(geteuid() == 0 && argc == 2, "需要root和操作参数");
    umask(077);
    struct statfs fs;
    struct stat dir;
    int d = open(".", O_DIRECTORY | O_RDONLY | O_CLOEXEC);
#ifdef PIANO_LOOP_LAB
    need(d >= 0 && !fstat(d, &dir) && major(dir.st_dev) == 7, "仅支持回环实验卷");
    if (!strcmp(argv[1], "ext4-lab")) {
        const unsigned long long bytes = GIB / 4;
        int fd = openat(d, "ubuntu.img", O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
        struct stat st;
        need(fd >= 0 && !fstat(fd, &st) && st.st_dev == dir.st_dev &&
             !fstatfs(fd, &fs) && fs.f_type == EXT4_SUPER_MAGIC && S_ISREG(st.st_mode) &&
             st.st_size == (off_t)bytes && st.st_nlink == 1 && st.st_uid == 0,
             "需要临时ext4实验文件");
        fprintf(stderr, "ext4范围数 %u\n", inspect_ranges(fd, bytes));
        return 0;
    }
#endif
    need(d >= 0 && !fstat(d, &dir) && !dir.st_uid && (dir.st_mode & 07777) == 0700 &&
         !fstatfs(d, &fs) && (unsigned long)fs.f_type == F2FS_SUPER_MAGIC &&
         fs.f_bsize == 4096, "仅限私有4KiB F2FS目录");
    const char *name = "hyperos.img";
    int policy = 0;
    need(!ioctl(d, FS_IOC_GETFLAGS, &policy), "无法读取目录属性");
    fprintf(stderr, "目录：文件级加密=%d，压缩=%d\n",
            !!(policy & FS_ENCRYPT_FL), !!(policy & FS_COMPR_FL));
    if (!strcmp(argv[1], "policy")) return 0;
    if (!strcmp(argv[1], "reserve")) {
        struct stat st;
        need(fstatat(d, name, &st, AT_SYMLINK_NOFOLLOW) < 0 && errno == ENOENT,
             "已有文件或路径异常");
        need(fs.f_bavail >= (CAP + 20 * GIB) / 4096, "至少需要36GiB可用空间");
        int fd = openat(d, ".", O_TMPFILE | O_RDWR | O_CLOEXEC, 0600);
        need(fd >= 0, "内核或权限不允许匿名临时文件");
        int initial = 0;
        need(!ioctl(fd, FS_IOC_GETFLAGS, &initial), "无法读取新文件属性");
        need(!(initial & FS_ENCRYPT_FL), "新文件继承了文件级加密");
        need(!(initial & FS_COMPR_FL), "新文件继承了压缩");
        __u32 pin = 1;
        need(!ioctl(fd, F2FS_IOC_SET_PIN_FILE, &pin), "无法固定文件");
        need(!fallocate(fd, 0, 0, CAP) && !fsync(fd), "预留失败");
        check(fd);
        need(!fstatfs(d, &fs) && fs.f_bavail >= 20 * GIB / 4096, "剩余空间不足20GiB");
        need(!linkat(fd, "", d, name, AT_EMPTY_PATH), "无法发布文件");
        need(!fsync(d), "目录同步失败，请保留文件");
        close(fd);
    } else need(!strcmp(argv[1], "inspect"), "不支持的操作");
    int fd = openat(d, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
    need(fd >= 0, "无法打开预留文件");
    check(fd);
    return 0;
}
