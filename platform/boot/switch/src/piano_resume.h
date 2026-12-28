/* SPDX-License-Identifier: MIT
 * 项目 PianoCore
 * 文件 piano_resume.h
 * 作者 Codex
 * 日期 2026-12-28
 * 仅供Android首次挂载前的init使用。恢复镜像成功时本次启动不会继续执行。
 */
#pragma once

#include "piano_probe.h"

#include <android-base/file.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include <string>

namespace piano {

enum class BootPolicy { Standard, Guarded, Invalid };

// 需同时具备专用内核入口和可信ramdisk配置。配置不完整时不得走默认恢复路径。
inline BootPolicy GetBootPolicy(const char* directory) {
    const bool kernel = access("/sys/power/piano_resume", F_OK) == 0;
    if (!kernel && errno != ENOENT) return BootPolicy::Invalid;
    struct stat info {};
    const bool configured = lstat(directory, &info) == 0;
    if (!configured && errno != ENOENT) return BootPolicy::Invalid;
    if (configured != kernel || (configured && !S_ISDIR(info.st_mode))) return BootPolicy::Invalid;
    return kernel ? BootPolicy::Guarded : BootPolicy::Standard;
}

// 一次写入对应一次授权尝试。遇到短写或中断不能重发。
inline bool SubmitResume(const std::string& path) {
    if (getpid() != 1 || path.empty()) return false;
    int fd = open("/sys/power/piano_resume", O_WRONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return false;
    ssize_t written = write(fd, path.data(), path.size());
    return close(fd) == 0 && written == static_cast<ssize_t>(path.size());
}

// 只向本次启动的检查工具报告设备号。内核不会把该文件作为授权依据。
inline bool RecordColdDevice(const std::string& number) {
    if (getpid() != 1 || number.empty()) return false;
    int fd = open("/dev/.piano-resume", O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
                  S_IRUSR);
    if (fd < 0) return false;
    bool ok = android::base::WriteStringToFd(number + "\n", fd);
    return close(fd) == 0 && ok;
}

// 必须先由可信端核实卷和镜像，再允许用户空间读取交换区签名。
inline bool ResumeBeforeMount(const std::string& mapping) {
    using android::base::ReadFileToString;
    if (getpid() != 1) return false;
    std::string resume, offset, outer, inner;
    if (!ReadFileToString("/sys/power/resume", &resume) || resume != "0:0\n" ||
        !ReadFileToString("/sys/power/resume_offset", &offset) || offset != "0\n" ||
        !ReadFileToString("/piano/luks.uuid", &outer) || outer.size() != 36 ||
        !ReadFileToString("/piano/swap.uuid", &inner) || inner.size() != 36) {
        return false;
    }
    for (const char* name : {"qseecom_proxy", "si_core_module", "mem_object", "smcinvoke_dlkm"}) {
        const auto module = std::string("/sys/module/") + name;
        if (access(module.c_str(), F_OK) != 0) return false;
    }
    struct stat info {};
    if (mapping.empty() || LocateVolume("hyperos", "/dev/block") != mapping ||
        lstat(mapping.c_str(), &info) != 0 || !S_ISBLK(info.st_mode) ||
        !MatchesVolume(info.st_rdev, "hyperos")) {
        return false;
    }
    const auto expected = std::to_string(major(info.st_rdev)) + ":" +
                          std::to_string(minor(info.st_rdev));
    struct stat after {};
    if (!SubmitResume(mapping) || !ReadFileToString("/sys/power/resume", &resume) ||
        resume != expected + "\n" || LocateVolume("hyperos", "/dev/block") != mapping ||
        lstat(mapping.c_str(), &after) != 0 || !S_ISBLK(after.st_mode) ||
        after.st_rdev != info.st_rdev) {
        return false;
    }
    std::string number;
    const auto image = Probe("/piano/resolve", "hyperos", outer.c_str(), inner.c_str(),
                             mapping.c_str(), number);
    if (!AllowColdInspection(image) || number != expected) return false;
    return RecordColdDevice(number);
}

}  // namespace piano
