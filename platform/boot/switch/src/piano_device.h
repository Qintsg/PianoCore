/* SPDX-License-Identifier: MIT
 * 项目 PianoCore
 * 文件 piano_device.h
 * 作者 Codex
 * 日期 2026-12-28
 * Android 17首次挂载/metadata之前，按活动映射初始化本次启动的设备节点。
 */
#pragma once

#include "block_dev_initializer.h"
#include "piano_resume.h"

#include <libdm/dm.h>
#include <string>

namespace piano {

inline bool ResumeBeforeMetadata(android::init::BlockDevInitializer& devices) {
    const auto policy = GetBootPolicy("/piano");
    if (policy == BootPolicy::Standard) return true;
    if (policy != BootPolicy::Guarded || getpid() != 1) return false;
    auto& dm = android::dm::DeviceMapper::Instance();
    const std::string name = "piano-hyperos";
    std::string path;
    return dm.GetState(name) == android::dm::DmDeviceState::ACTIVE &&
           dm.GetDmDevicePathByName(name, &path) && devices.InitDmDevice(path) &&
           ResumeBeforeMount(path);
}

}  // namespace piano
