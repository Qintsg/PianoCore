/* 项目：PianoSwitch
 * 文件：unlock.c
 * 作者：Codex
 * 日期：2026-12-28
 * 从匿名管道接收一次性传递的64字节卷口令，验证LUKS2身份后创建映射。
 */
#define _GNU_SOURCE
#include <libcryptsetup.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/vfs.h>
#include <linux/magic.h>
#include <unistd.h>
#include <uuid/uuid.h>

int main(int argc, char **argv) {
    if (argc != 4 || geteuid() != 0 || prctl(PR_SET_DUMPABLE, 0) != 0) return 2;
    const char *name;
    if (!strcmp(argv[1], "ubuntu")) name = "piano-ubuntu";
    else if (!strcmp(argv[1], "hyperos")) name = "piano-hyperos";
    else return 2;
    struct stat sb;
    struct statfs fs;
    uuid_t expected, actual;
    if (uuid_parse(argv[2], expected) || uuid_is_null(expected) ||
        stat(argv[3], &sb) || !S_ISBLK(sb.st_mode) ||
        fstat(0, &sb) || !S_ISFIFO(sb.st_mode) ||
        fstatfs(0, &fs) || fs.f_type != PIPEFS_MAGIC) return 2;
    struct crypt_device *cd = NULL;
    if (crypt_init(&cd, argv[3]) < 0) return 3;
    int result = 3;
    if (crypt_load(cd, CRYPT_LUKS2, NULL) < 0) goto done;
    const char *id = crypt_get_uuid(cd);
    if (!id || uuid_parse(id, actual) || uuid_compare(expected, actual)) goto done;
    if (crypt_status(cd, name) != CRYPT_INACTIVE) goto done;
    unsigned char *secret = mmap(NULL, 4096, PROT_READ | PROT_WRITE,
                                 MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (secret == MAP_FAILED) goto done;
    result = 4;
    if (mlock(secret, 4096) || madvise(secret, 4096, MADV_DONTDUMP)) goto clear;
    size_t used = 0;
    while (used < 65) {
        ssize_t n = read(0, secret + used, 65 - used);
        if (n < 0) goto clear;
        if (!n) break;
        used += (size_t)n;
    }
    if (used != 64) goto clear;
    close(0);
    result = crypt_activate_by_passphrase(cd, name, CRYPT_ANY_SLOT,
                                           (const char *)secret, used, 0) < 0 ? 5 : 0;
clear:
    explicit_bzero(secret, 4096);
    munmap(secret, 4096);
done:
    crypt_free(cd);
    return result;
}
