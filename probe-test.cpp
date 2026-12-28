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
    auto result = piano::Probe(argv[1], argv[2], argv[3], argv[4], argv[5], number);
    if (result == piano::Image::Invalid && number.empty()) return 2;
    return result == piano::Image::Cold && !number.empty() ? 0 : 1;
}
