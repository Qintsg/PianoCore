// SPDX-License-Identifier: MIT
/*
 * 项目 PianoCore
 * 文件 keymint-report.cpp
 * 作者 Codex
 * 日期 2026-12-30
 * 只查询默认KeyMint的Binder元数据，不执行KeyMint或厂商扩展方法。
 */
#include <android/binder_ibinder.h>
#include <android/binder_manager.h>
#include <stdio.h>

int main(void)
{
    static const char instance[] = "android.hardware.security.keymint.IKeyMintDevice/default";
    puts(AServiceManager_isDeclared(instance) ? "KeyMint声明可见" : "未确认KeyMint声明");
    AIBinder *device = AServiceManager_checkService(instance);
    if (!device) {
        puts("KeyMint服务不可见，无法判断附加扩展");
        return 2;
    }

    AIBinder *extension = nullptr;
    binder_status_t status = AIBinder_getExtension(device, &extension);
    if (status != STATUS_OK) {
        AIBinder_decStrong(device);
        printf("KeyMint扩展查询失败，Binder状态码 %d\n", (int)status);
        return 3;
    }
    if (extension) {
        AIBinder_decStrong(extension);
        puts("KeyMint存在附加扩展，功能未确认");
    } else {
        puts("KeyMint默认实例未附加扩展");
    }
    AIBinder_decStrong(device);
    return 0;
}
