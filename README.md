# PianoCore

**小米平板8 Pro**（`piano`，骁龙8至尊版SM8750）的内核、设备适配、启动和虚拟化开发仓库。

[English](README.en.md) · [实现记录](platform/docs/implementation.md) · [平台开发指南](platform/) · [Ubuntu安装与维护](docs/UBUNTU.md) · [系统切换](platform/boot/switch/docs/cold.md)

PianoCore基于[yzddmr6的Ubuntu移植项目](https://github.com/yzddmr6/xiaomipad-8pro-mainline)。发行版工具与设备包沿用上游目录，新增工作按硬件和功能放在[platform/](platform/)。同一份引导代码、设备记录和固件可以供不同系统使用。

## 从哪里开始

| 要做的事 | 入口 |
| --- | --- |
| 在平板上安装Ubuntu 26.04 LTS | [上游发行版说明](docs/UBUNTU.md) · [安装](docs/INSTALL.md) · [恢复](docs/FLASHING.md) |
| 通过现有Visor菜单切换系统 | [Ubuntu电源菜单](platform/boot/switch/docs/cold.md#gnome电源菜单) · [HyperOS电源菜单](platform/boot/switch/android/power-menu/) · [启动流程](platform/boot/) |
| 构建内核或适配硬件 | [内核版本与构建](platform/kernel/) · [Android内核](platform/kernel/android/) · [输入设备](platform/devices/input/) · [指纹](platform/devices/fingerprint/) |
| 研究Gunyah虚拟化 | [EFI资源交接](platform/virtualization/gunyah/) · [来宾固件](platform/virtualization/edk2/) · [GunyahVM](docs/VIRTUALIZATION.zh-CN.md) |
| 复查实验和历史记录 | [实机与离线测试记录](platform/docs/implementation.md) · [交替休眠](platform/boot/switch/docs/kernel.md) · [存储演练](platform/storage/) |

## ⚠️ 安装前请阅读

首次安装Ubuntu会清除Android数据。请先阅读[上游安装须知](docs/UBUNTU.md#️-安装前请阅读)，准备可恢复的独立备份，并确认当前启动方式。下载系统镜像请使用[上游发布页](https://github.com/yzddmr6/xiaomipad-8pro-mainline/releases)。

**Visor已列出HyperOS和Ubuntu的设备**请先核对[适用条件](platform/boot/switch/docs/cold.md)。上游默认切换工具会写入启动镜像。这里的正常重启切换使用原有菜单，关闭当前系统及应用。切换前请保存工作。先安装Ubuntu端Cold 1.3.1，再导入同版Android模块。从Android切到常规Ubuntu及本次会话返回时，Visor留出2秒手动改选。实机自动往返尚待验证。

## 硬件支持

[上游硬件支持表](docs/UBUNTU.md#硬件支持)列出发行版的完整支持范围。下表记录截至2026-12-29在一台BOE屏平板上的验证结果。

| 项目 | 已验证 | 仍需确认 |
| --- | --- | --- |
| Ubuntu与HyperOS | 两套系统都能手动启动，默认项为HyperOS。已在四项菜单的EFI副本上验证选择与还原 | 四项菜单完整预检、Android模块导入和自动往返 |
| Gunyah | Ubuntu启动时能取得资源管理器信息，驱动曾创建设备节点 | 9216MiB来宾在`MEM_ACCEPT`阶段返回`0x9` |
| 触控笔、键盘和触控板 | 焦点触控笔Pro可登记和移动，键盘与触控板可用 | Codex部分区域点击、键盘重连认证 |
| 侧边指纹 | Android驱动对象已部分链接 | Ubuntu尚未发现指纹设备 |
| 保留应用的切换 | 临时加密卷、离线映射、[Android内核链接与两槽UFS接口检查](platform/kernel/android/gki.md) | QTEE跨启动授权、小米存储配置和两端实机恢复 |

交替休眠默认关闭。分区调整已暂停。[正常重启切换](platform/boot/switch/docs/cold.md)无需改变分区大小，也不依赖实验内核。

## 开发与验证

按[平台开发指南](platform/)准备依赖后，在仓库根目录运行以下命令。检查只用本地源码和临时文件，无需管理员权限。

```sh
make -C platform check
```

构建完整Ubuntu发行版请参阅[构建说明](docs/BUILD.md)。公开问题请注明机型、内核版本和复现步骤，移除设备标识、配对信息、个人路径和原始日志中的敏感内容。

## 致谢与许可证

感谢[上游Ubuntu移植项目](https://github.com/yzddmr6/xiaomipad-8pro-mainline)、[linux-sm8750](https://github.com/yzddmr6/linux-sm8750)及[原项目列出的贡献者](docs/UBUNTU.md#致谢与许可证)。PianoCore自有集成代码采用[MIT许可](LICENSE)。内核补丁和第三方组件沿用各自许可，具体来源和例外见[NOTICE](NOTICE)与[固件说明](firmware/README.md#distribution-policy)。
