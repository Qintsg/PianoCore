/* 项目：PianoSwitch
 * 文件：probe-test.cpp
 * 作者：Codex
 * 日期：2026-12-28
 * 在临时加密卷上验证早期启动调用和拒绝条件。
 */
#include "piano_probe.h"

int main(int argc, char** argv) {
    if (argc != 6) return 1;
    std::string number;
    const auto mapped = piano::LocateVolume(argv[2], "/dev");
    struct stat expected {}, found {};
    if (mapped.empty() || stat(argv[5], &expected) || stat(mapped.c_str(), &found) ||
        expected.st_rdev != found.st_rdev) return 2;
    auto result = piano::Probe(argv[1], argv[2], argv[3], argv[4], mapped.c_str(), number);
    if (result == piano::Image::Invalid && number.empty()) return 2;
    return piano::AllowColdInspection(result) && !number.empty() ? 0 : 1;
}
