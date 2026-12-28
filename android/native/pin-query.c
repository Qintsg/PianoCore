/* 项目：PianoSwitch
 * 文件：pin-query.c
 * 作者：Codex
 * 日期：2026-12-28
 * 只对模块自身文件查询F2FS接口，不改变固定状态或读取物理地址。
 */
#include <fcntl.h>
#include <linux/f2fs.h>
#include <linux/magic.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/vfs.h>
#include <unistd.h>

int main(void) {
    int fd = open("module.prop", O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    struct stat st;
    struct statfs fs;
    if (fd < 0 || fstat(fd, &st) || !S_ISREG(st.st_mode) || fstatfs(fd, &fs)) return 1;
    if ((unsigned long)fs.f_type != F2FS_SUPER_MAGIC) {
        puts("模块文件不在标准F2FS上，跳过固定状态查询。");
        return 2;
    }
    __u32 value = 0;
    if (ioctl(fd, F2FS_IOC_GET_PIN_FILE, &value)) {
        perror("F2FS_IOC_GET_PIN_FILE");
        return 3;
    }
    puts("F2FS支持查询固定状态，未测试固定写入或跨启动稳定性。");
    close(fd);
    return 0;
}
