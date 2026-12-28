/* 项目：PianoSwitch
 * 文件：piano_probe.h
 * 作者：Codex
 * 日期：2026-12-28
 * 早期启动时调用静态识别程序，拒绝子进程错误或设备号不符。
 */
#pragma once
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/wait.h>
#include <unistd.h>
#include <string>

namespace piano {
enum class Image { Invalid, Cold, Resume };

// 未接入可信恢复授权时，只允许明确识别的普通交换区通过只读检查。
constexpr bool AllowColdInspection(Image image) {
    return image == Image::Cold;
}
static_assert(!AllowColdInspection(Image::Invalid));
static_assert(!AllowColdInspection(Image::Resume));

// 只接受本次内核实际发布的同名映射。设备号由内核分配，不能跨启动保存。
inline bool MatchesVolume(dev_t dev, const std::string& os) {
    if (os != "ubuntu" && os != "hyperos") return false;
    const std::string attr = "/sys/dev/block/" + std::to_string(major(dev)) +
                             ":" + std::to_string(minor(dev)) + "/dm/name";
    int fd = open(attr.c_str(), O_RDONLY | O_CLOEXEC);
    if (fd < 0) return false;
    char text[128];
    ssize_t n = read(fd, text, sizeof text);
    close(fd);
    return n > 0 && std::string(text, n) == "piano-" + os + "\n";
}

inline std::string LocateVolume(const std::string& os, const std::string& directory) {
    DIR* entries = opendir(directory.c_str());
    if (!entries) return {};
    std::string result;
    for (;;) {
        errno = 0;
        auto* entry = readdir(entries);
        if (!entry) {
            if (errno) result.clear();
            break;
        }
        std::string name(entry->d_name);
        if (name.rfind("dm-", 0) != 0) continue;
        std::string path = directory + "/" + name;
        struct stat info {};
        if (lstat(path.c_str(), &info) || !S_ISBLK(info.st_mode) ||
            !MatchesVolume(info.st_rdev, os)) continue;
        if (!result.empty()) {
            result.clear();
            break;
        }
        result = path;
    }
    closedir(entries);
    return result;
}

inline Image Probe(const char* tool, const char* os, const char* outer,
                   const char* inner, const char* path, std::string& number) {
    number.clear();
    struct stat info {};
    if (stat(path, &info) || !S_ISBLK(info.st_mode) ||
        !MatchesVolume(info.st_rdev, os)) return Image::Invalid;
    int out[2];
    if (pipe2(out, O_CLOEXEC)) return Image::Invalid;
    pid_t child = fork();
    if (child == 0) {
        close(out[0]);
        if (dup2(out[1], STDOUT_FILENO) < 0) _exit(126);
        close(out[1]);
        execl(tool, tool, os, outer, inner, path, static_cast<char*>(nullptr));
        _exit(127);
    }
    close(out[1]);
    if (child < 0) {
        close(out[0]);
        return Image::Invalid;
    }
    char buf[64];
    std::string answer;
    ssize_t n;
    do {
        n = read(out[0], buf, sizeof buf);
        if (n > 0) answer.append(buf, n);
    } while ((n > 0 || (n < 0 && errno == EINTR)) && answer.size() < sizeof buf);
    close(out[0]);
    int status = 0;
    pid_t done;
    do { done = waitpid(child, &status, 0); } while (done < 0 && errno == EINTR);
    if (done != child || !WIFEXITED(status) || WEXITSTATUS(status) || n != 0)
        return Image::Invalid;
    struct stat after {};
    if (stat(path, &after) || !S_ISBLK(after.st_mode) || after.st_rdev != info.st_rdev ||
        !MatchesVolume(after.st_rdev, os))
        return Image::Invalid;
    const auto dev = std::to_string(major(info.st_rdev)) + ":" +
                     std::to_string(minor(info.st_rdev));
    if (answer != "cold\n" && answer != dev + "\n") return Image::Invalid;
    number = dev;
    return answer == "cold\n" ? Image::Cold : Image::Resume;
}
}
