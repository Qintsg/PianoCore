/* 项目：PianoSwitch
 * 文件：test-fscrypt.c
 * 作者：Codex
 * 日期：2026-12-28
 * 在测试回环卷内新建加密目录，验证预留程序能拒绝继承的加密策略。
 */
#include <fcntl.h>
#include <linux/fscrypt.h>
#include <linux/magic.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/random.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/vfs.h>
#include <unistd.h>

int main(void) {
    struct stat st;
    struct statfs fs;
    int root = open(".", O_DIRECTORY | O_RDONLY);
    if (root < 0 || fstat(root, &st) || major(st.st_dev) != 7 ||
        fstatfs(root, &fs) || fs.f_type != F2FS_SUPER_MAGIC ||
        mkdirat(root, "encrypted", 0700)) return 1;
    int dir = openat(root, "encrypted", O_DIRECTORY | O_NOFOLLOW | O_RDONLY);
    struct fscrypt_add_key_arg *key = calloc(1, sizeof(*key) + 64);
    if (dir < 0 || !key || getrandom(key->raw, 64, 0) != 64) return 2;
    key->key_spec.type = FSCRYPT_KEY_SPEC_TYPE_IDENTIFIER;
    key->raw_size = 64;
    int rc = ioctl(dir, FS_IOC_ADD_ENCRYPTION_KEY, key);
    explicit_bzero(key->raw, 64);
    if (rc) return 3;
    struct fscrypt_policy_v2 policy = {
        .version = FSCRYPT_POLICY_V2,
        .contents_encryption_mode = FSCRYPT_MODE_AES_256_XTS,
        .filenames_encryption_mode = FSCRYPT_MODE_AES_256_CTS
    };
    memcpy(policy.master_key_identifier, key->key_spec.u.identifier,
           sizeof(policy.master_key_identifier));
    free(key);
    return ioctl(dir, FS_IOC_SET_ENCRYPTION_POLICY, &policy) ? 4 : 0;
}
