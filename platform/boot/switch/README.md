# PianoSwitch

小米平板8 Pro（piano）的Ubuntu与HyperOS切换工具。[PianoCore](../../README.md)在这里维护两种启动流程。

使用[正常重启切换](docs/cold.md)前请保存工作。Ubuntu端可从[GNOME电源菜单](docs/cold.md#gnome电源菜单)或应用列表发起，Android端可在[HyperOS电源菜单](android/power-menu/)左滑并确认，或在SukiSU Nova里执行。`PianoSwitch-Cold-1.3.1.zip`可以绑定两项菜单或追加了Auth、Hall的四项菜单。先升级Ubuntu，再导入Android模块。从Android切到常规Ubuntu，以及在该次Ubuntu会话中返回HyperOS时，Visor倒计时均设为2秒。四项菜单尚未实测自动往返。

[保留应用的交替休眠](docs/usage.md)仍在研究。两个ARM64 Linux会话已在[同一ext4镜像内的两个加密文件](docs/tests.md#两个arm64会话交替休眠)上交替休眠和恢复，原来的SQLite内存事务均可继续提交。[UFS离线接口检查](../../kernel/android/gki.md)已通过。量产固件的跨启动授权、五项存储配置和实机恢复仍待确认。不要刷入实验补丁或在日常设备上触发休眠。

## 当前能力

| 功能 | 已验证范围 | 尚缺条件 |
| --- | --- | --- |
| 正常重启切换 | 已用本机四项菜单打包1.2，在EFI副本上通过两端还原测试 | Android导入和双向自动启动 |
| Visor一次性启动请求 | 在EFI副本上写入、撤销、拒绝覆盖 | 实机引导、失败回退 |
| 独立加密卷 | 临时ext4双文件恢复内存事务，F2FS卸载后重建映射并只读解锁 | 实机范围固定、可信映射和授权 |
| 读写隔离 | Ubuntu临时块设备的并发读写测试，Android 6.6.118内核与96个模块链接 | 原厂驱动、恢复回调和异常断电验证 |
| 跨启动授权 | 已核对A槽服务与策略、两槽UFS恢复路径，验证Android 17入口会拒绝普通进程 | 受支持的可信应用接口、一次性授权和密钥更新 |

## 本地构建

在ARM64 Ubuntu上安装make、GCC、G++、libblkid-dev、uuid-dev和libcryptsetup-dev。在`platform/boot/switch`目录运行以下命令编译本地工具、检查脚本语法并测试启动目标识别。这一步无需root权限。

```sh
make check
```

只检查默认KeyMint的附加扩展时，按[构建说明](docs/usage.md#检查默认keymint实例的附加扩展)准备NDK和VNDK，用`make keymint-report`单独生成`private/PianoSwitch-KeyMint-1.0.zip`。

正常切换用`make cold`，参数见[冷启动切换说明](docs/cold.md)。仅需[采集休眠条件](docs/usage.md#检查条件)时运行`make report`，无需准备引导器。构建下表中的全部模块需要[Visor源码及构建依赖](docs/usage.md)。产物保存在本地的`private/`目录。

```sh
make visor VISOR_SRC=/path/to/Visor-BootManager
make modules
```

| 文件 | 用途 |
| --- | --- |
| `PianoSwitch.zip` | SukiSU Nova主模块，默认执行检查 |
| `PianoSwitch-Report-1.4.zip` | 检查本次启动的恢复参数名、F2FS内核能力、数据卷特性、挂载选项和UFS属性，向rescue写入报告 |
| `PianoSwitch-Space-16GiB-v1.2.zip` | 在Android内预留16GiB，重复导入仅检查。卸载模块会保留文件 |

## 源码和文档

| 目录 | 内容 |
| --- | --- |
| [android](android/) | 模块安装脚本、原生工具和首次挂载实验补丁 |
| [kernel](kernel/) | Android 6.6休眠与设备映射隔离补丁 |
| [uefi](uefi/) | Visor补丁、启动请求识别和上游许可 |
| [runtime](runtime/) · [ubuntu](ubuntu/) | 双系统切换脚本、Ubuntu预检和空间预留 |
| [src](src/) | 加密卷解锁、身份检查和独占访问工具 |
| [scripts](scripts/) · [tools](tools/) | 构建脚本、固件和服务离线检查工具 |
| [tests](tests/) | 临时卷、引导协议和内核编译测试 |

- [构建和使用](docs/usage.md)
- [早期解锁与原厂授权](docs/qtee.md)
- [内核隔离与等待条件](docs/kernel.md)
- [本地测试和空间要求](docs/tests.md)

## 许可

项目自有代码采用[MIT许可](LICENSE)。Linux内核补丁遵循GPL-2.0-only。Visor原有代码保留[BSD-2-Clause许可](uefi/Visor-LICENSE.txt)。Android平台补丁涉及的上游代码沿用其原有许可。原厂固件和设备报告不随仓库分发。
