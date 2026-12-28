/* 项目：PianoSwitch
 * 文件：piano_probe.h
 * 作者：Codex
 * 日期：2026-12-28
 * 早期启动时调用静态识别程序，拒绝子进程错误或设备号不符。
 */
#pragma once
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/wait.h>
#include <unistd.h>
#include <string>

namespace piano {
enum class Image { Invalid, Cold, Resume };

inline Image Probe(const char* tool, const char* os, const char* outer,
                   const char* inner, const char* path, std::string& number) {
    number.clear();
    struct stat info {};
    if (stat(path, &info) || !S_ISBLK(info.st_mode)) return Image::Invalid;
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
    if (stat(path, &after) || !S_ISBLK(after.st_mode) || after.st_rdev != info.st_rdev)
        return Image::Invalid;
    const auto dev = std::to_string(major(info.st_rdev)) + ":" +
                     std::to_string(minor(info.st_rdev));
    if (answer != "cold\n" && answer != dev + "\n") return Image::Invalid;
    number = dev;
    return answer == "cold\n" ? Image::Cold : Image::Resume;
}
}
