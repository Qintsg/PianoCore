/* 项目：PianoSwitch
 * 文件：hold-share.c
 * 作者：Codex
 * 日期：2026-12-28
 * 仅在共享块设备无人挂载时允许子进程继续，执行期间持有内核独占引用。
 */
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc < 3) return 2;
    int fd = open(argv[1], O_RDONLY | O_EXCL | O_NONBLOCK);
    if (fd < 0) {
        perror("无法独占共享卷");
        return 3;
    }
    struct stat st;
    if (fstat(fd, &st) || !S_ISBLK(st.st_mode)) return 4;
    if (fd != 9) {
        if (dup2(fd, 9) < 0) return 5;
        close(fd);
    }
    execvp(argv[2], &argv[2]);
    perror("启动失败");
    return 6;
}
