# 启动和系统切换

2026-12-29在开发机运行`bootctl status`，显示UEFI 2.70、Project Silicium 1.00和Visor 1.5.7。`LoaderEntries`依次列出`hyperos`、`ubuntu`、`ubuntu-auth`、`ubuntu-hall`，本次`LoaderEntrySelected`为`ubuntu-hall`。按[本机菜单模板](switch/scripts/visor-piano.conf.in)，默认HyperOS调用`AndroidBoot.efi`，第二项Ubuntu调用[PianoGunyah.efi](../virtualization/gunyah/)。末尾两项供单独测试。

[piano-uefi的设备适配](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/docs/DETAILS.md#L148-L155)使用Mu-Silicium固件框架，内存映射和平台配置表来自[Project SunUEFI](https://github.com/slwyts/Project-SunUEFI)。`sunuefi_esp`和`sunuefi_root`是本机分区名。识别正在使用的固件应查本次启动报告，分区名和固件版本字符串都不能确定具体的源码提交。

Visor负责选择启动入口，PianoSwitch负责发起切换。原厂引导器交给Android的内核和设备树由[AndroidBoot](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/uefi/pianoPkg/Application/AndroidBoot/AndroidBoot.c#L172-L226)接手。交替休眠还需要[Android侧的镜像认证和跨启动授权](switch/docs/qtee.md)，菜单无法完成这些操作。

| 目标 | 入口 | 状态 |
| --- | --- | --- |
| 保留现有系统迁移引导 | [SunUEFI兼容性检查](sunuefi.md) | 已对照两套启动文件和设备树，尚未在本机试启动SunUEFI |
| 保存工作后切换系统 | [正常重启切换](switch/docs/cold.md) | 四项菜单的EFI副本已通过选择和还原测试，尚待两端预检及自动往返 |
| 切换时保留应用 | [交替休眠实验](switch/docs/usage.md) | 早期存储授权、恢复后的设备访问和实机恢复尚待验证 |
| 了解原始发行版切换方式 | [上游引导工具](../../device/boot/) · [原版Android模块](../../device/android/piano-switch-ksu/) | 针对原始安装布局，部署前须确认当前启动方式 |

[PianoSwitch源码](switch/)保留独立的构建入口与测试。正常切换和休眠实验使用不同的包。新增系统时，需要分别确认Visor入口ID、引导文件、根设备、一次性请求和异常恢复，再扩展对应配置与测试。实际菜单、设备标识和可恢复备份保存在本机。
