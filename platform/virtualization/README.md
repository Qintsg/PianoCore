# Gunyah虚拟化

| 位置 | 作用 | 验证方法 |
| --- | --- | --- |
| [gunyah](gunyah/) | 宿主机的EFI应用。将本次启动的资源管理器信息交给Linux | `./build.sh`读取离线设备树，编译并运行资源交接测试 |
| [edk2](edk2/) | ARM64虚拟机的通用固件 | 参照[Windows构建记录](../../tools/windows.lock.json)确认固件来源 |
| [device/virtualization](../../device/virtualization/) | 上游模块加载、虚拟化工具和驱动适配 | 见[虚拟化说明](../../docs/VIRTUALIZATION.zh-CN.md)和[构建流程](../../docs/BUILD-VIRTUALIZATION.md) |

`PianoGunyah.efi`运行在平板启动阶段。`firmware.fd`由虚拟机使用，不能写入平板的EFI入口。虚拟机系统盘和每台设备的固件变量留在本机。

Ubuntu会在早期启动时遮蔽部分设备树节点，让桌面服务把平板识别为物理设备。可用GunyahVM读取固件信息。核对时要分清资源是否存在、驱动是否加载、用户是否有权访问设备及来宾能否进入用户空间。
