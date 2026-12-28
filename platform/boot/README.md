# 启动和系统切换

当前的Visor 1.5.7菜单包含两个入口，默认选中HyperOS。Ubuntu直接调用[PianoGunyah.efi](../virtualization/gunyah/)，无需单独的虚拟化入口。

| 目标 | 入口 | 状态 |
| --- | --- | --- |
| 保存工作后切换系统 | [正常重启切换](switch/docs/cold.md) | Ubuntu桌面入口和Android模块共用现有菜单，已通过副本测试 |
| 切换时保留应用 | [交替休眠实验](switch/docs/usage.md) | 早期存储授权、恢复后的设备访问和实机恢复尚待验证 |
| 了解原始发行版切换方式 | [上游引导工具](../../device/boot/) · [原版Android模块](../../device/android/piano-switch-ksu/) | 针对原始安装布局，部署前须确认当前启动方式 |

[PianoSwitch源码](switch/)保留独立的构建入口与测试。正常切换和休眠实验使用不同的包。新增系统时，需要分别确认Visor入口ID、引导文件、根设备、一次性请求和异常恢复，再扩展对应配置与测试。实际菜单、设备标识和可恢复备份保存在本机。
