# PianoCore平台开发指南

[项目首页](../README.md) · [实现记录](docs/implementation.md) · [上游Ubuntu指南](../docs/UBUNTU.md) · [组件来源](../NOTICE)

## 文件放在哪里

| 工作 | PianoCore维护目录 | 发行版或配套项目 |
| --- | --- | --- |
| Ubuntu内核版本、配置和设备树 | [kernel](kernel/) | [版本记录](../kernel/source.json) · [构建脚本](../tools/build-kernel.sh) · [linux-sm8750](https://github.com/yzddmr6/linux-sm8750) |
| Android内核与硬件标识 | [kernel/android](kernel/android/) | [原厂UFS、QTEE和GKI实验](kernel/android/gki.md) · [小米公开源码对应版本](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/tree/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71) |
| 外设、侧边指纹 | [devices](devices/) | [设备包](../device/) · [固件及来源](../firmware/) |
| Gunyah宿主引导、来宾固件 | [virtualization](virtualization/) | [虚拟化设备包](../device/virtualization/) · [构建说明](../docs/BUILD-VIRTUALIZATION.md) |
| Visor启动、PianoSwitch | [boot](boot/) | [发行版启动工具](../device/boot/) |
| 离线报告、分区演练 | [storage](storage/) | [上游安装布局](../docs/INSTALL.md) |

驱动适配记录放在对应硬件目录。配合内核的用户态工具要注明提供所需接口的内核提交。跨系统逻辑与其测试放在[boot/switch](boot/switch/)，Android休眠流程用到的内核补丁也由该目录维护。新增操作系统时，在启动文档中注明入口、根设备、选择方式和失败时怎样回到菜单。

## 本地检查

在ARM64 Ubuntu上准备`build-essential`、`libblkid-dev`、`uuid-dev`、`libcryptsetup-dev`、`python3`、`patch`、`desktop-file-utils`、`systemd`和带`udevadm verify`的`udev`。从仓库根目录执行下列命令。

```sh
make -C platform check
```

[检查入口](Makefile)在临时目录编译切换工具，测试合法和非法启动目标，检查脚本、桌面文件、systemd单元和udev规则。手写笔补丁直接应用到上游源码的副本，再由Python编译检查。检查结束后清理临时目录。该命令不安装服务、不挂载分区，也不启动虚拟机。

### 按组件验证

| 任务 | 测试输入与边界 |
| --- | --- |
| [正常重启切换](boot/switch/docs/cold.md) | 本机EFI副本和根分区标识。打包、回环卷测试、部署和选择目标分开执行 |
| [交替休眠实验](boot/switch/docs/tests.md) | 独立临时卷和内核源码副本。记录占用空间及每项实际执行的测试 |
| [Android内核兼容性](kernel/android/) | 指定提交的源码、同一槽位的配置和模块。符号版本不一致时停止 |
| [Gunyah交接](virtualization/gunyah/) | 指定的EFI设备树和运行时设备树副本。准备来宾与实际启动来宾分开记录 |
| [输入设备](devices/input/) | 单独记录规则检查、连接与断开、输入事件和应用接收结果 |

完整发行版仍用[上游构建入口](../docs/BUILD.md)。`platform/`内的实验不会自动进入发行版镜像。任何涉及启动路径的改动都要写明恢复方式，并分清编译、离线副本和实机启动各自验证了什么。

## 与上游同步

`origin`指向`Qintsg/PianoCore`，`upstream`指向`yzddmr6/xiaomipad-8pro-mainline`。从GitHub新克隆的副本可以这样设置。

```sh
git clone https://github.com/Qintsg/PianoCore.git
cd PianoCore
git remote add upstream https://github.com/yzddmr6/xiaomipad-8pro-mainline.git
git fetch upstream main
git log --oneline HEAD..upstream/main
```

日常开发按主题提交到自己的分支。同步上游时保留PianoCore的首页和已发布历史，把上游两份README的变化同步到[中文指南](../docs/UBUNTU.md)和[英文指南](../docs/UBUNTU.en.md)，再核对链接和受影响的构建。向原项目贡献请遵守[上游贡献指南](../CONTRIBUTING.md)，内核和发行版分别提交。

## 公开材料与本机文件

- 公开源码、补丁、构建说明、已核实来源的通用固件和去除设备信息的测试结论。第三方授权及修改记在[NOTICE](../NOTICE)。
- 在组件的`private/`下保存本机输入、生成包、恢复材料和原始报告。[忽略规则](.gitignore)覆盖这些目录。上传前检查实际暂存的文件。
- 保留实验条件、日期、组件版本和可复现步骤。序列号、无线地址、密钥、分区标识、个人路径、完整日志和逐机校准数据留在本机。
