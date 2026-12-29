# 正常重启切换Ubuntu和HyperOS

这条路径会关闭正在运行的系统，切换前请保存工作。两端都使用已有的Visor入口，休眠卷、QTEE扩展和实验内核都不参与。Cold 1.2适用于小米平板8 Pro、Visor 1.5.7和twilight主题。每次构建只绑定一份完整菜单，默认项为HyperOS。

| 启动时读取的菜单 | Ubuntu可以从哪些入口发起切换 | 从Android返回 |
| --- | --- | --- |
| `dual` | Ubuntu | 第二项Ubuntu |
| `hall` | Ubuntu、Ubuntu Auth、Ubuntu Hall | 第二项Ubuntu |

两项菜单按HyperOS、Ubuntu排列。四项菜单在末尾依次增加Ubuntu Auth和Ubuntu Hall。需要测试Hall时请手动选择第四项。三项菜单、项目重排或任一启动参数变化都会阻止当前配置通过完整检查。

## 在Ubuntu上准备

在`platform/boot/switch`以普通用户运行。打包需要mtools、zip和当前设备未挂载时取得的512MiB ESP普通镜像文件。`ESP_IMAGE`指向离线副本，不能指向块设备。`menu`只查询本次启动的Visor版本、入口顺序和选中项。打包脚本依据[菜单模板](../scripts/visor-piano.conf.in)核对镜像中的菜单、启动文件和主题。

```sh
bash ubuntu/cold-hyperos.sh menu
make cold ESP_IMAGE="$ESP_IMAGE" ROOT_PARTUUID="$(lsblk -dnro PARTUUID /dev/disk/by-partlabel/sunuefi_root)"
bash tests/test-cold.sh "$ESP_IMAGE"
```

Android安装包为`private/PianoSwitch-Cold-1.2.zip`，Ubuntu配套配置保存在`private/cold-1.2/`。两份产物只用于生成配置的设备。

测试需要unzip、BusyBox、util-linux、dosfstools和允许本地用户管理自建回环设备的UDisks2。测试仅挂载`/dev/shm`里的镜像副本。GNOME桌面需要[gnome-session-inhibit](https://gnome.pages.gitlab.gnome.org/gnome-session/re02.html)，测试期间暂时阻止桌面抢先挂载，退出时自动解除。可用`BUSYBOX="$BUSYBOX_PATH" bash tests/test-cold.sh "$ESP_IMAGE"`指定Android所用的ARM64程序。

### 安装与预检

Ubuntu端需要sudo、systemd-boot-tools、zenity、pkexec、desktop-file-utils和systemd。首次安装运行`bash ubuntu/install-cold.sh`。已有1.1且保留本机`private/cold/`时，从带有[1.1源码](https://github.com/Qintsg/PianoCore/tree/4751c1c72a2124e29fbc70af09b7117116ab2f14/platform/boot/switch)的PianoCore本地Git仓库运行以下命令。

```sh
bash ubuntu/install-cold.sh --from-1.1
```

安装器用Git和tar在临时目录提取旧脚本，逐项比较已安装文件和旧配置。已有完整旧目录时也可用`bash ubuntu/install-cold.sh --previous "$OLD_SWITCH"`指定该目录。通过核对后，安装器用新配置检查当前系统与EFI，检查成功才会安装文件、启用`piano-cold-restore.service`和安装当前用户的桌面入口。安装过程不会设置目标或重启。只检查状态可右键桌面入口选择“只检查切换条件”，或运行`sudo /usr/local/lib/piano-switch/cold-hyperos.sh check`。

两端预检都要求实机的`BOOTAA64.EFI`、`AndroidBoot.efi`、`PianoGunyah.efi`和完整`boot.conf`与打包清单一致，检查常规Ubuntu所需的内核、initrd和设备树是否存在，并核对主题及未完成请求。两个测试入口的独立加载器和资源文件不在这四个绑定文件内。预检失败时保留现状，重新取得当前ESP副本核查。

### GNOME电源菜单

已装Cold的GNOME Shell 50用户可在本目录运行`gjs -m ubuntu/install-power-menu.js`。安装器保留当前用户的其他扩展设置，用原启动器创建电源菜单项，核对内容后从应用列表移除独立图标。新扩展在下次登录加载。当前会话仍可运行`/usr/local/lib/piano-switch/cold-launch.sh`，只检查时加参数`check`。

打开右上角快捷设置，点电源图标，选择“切换到HyperOS…”。入口跟随GNOME的重启权限，确认窗口默认取消。安装器用`NoDisplay=true`隐藏用户级Cold入口，并保留桌面ID，避免收藏栏改用发行版同名命令。要恢复应用列表显示，在本目录运行`cp ubuntu/piano-switch-to-android.desktop "${XDG_DATA_HOME:-$HOME/.local/share}/applications/"`，再停用扩展。请保留用户级文件。

## 两端如何操作

- **Ubuntu到HyperOS**。从电源菜单或应用列表打开“切换到HyperOS”，确认保存工作并完成系统授权。程序核对当前菜单及单次启动请求，写入`LoaderEntryOneShot=hyperos`并读回，然后请求systemd正常重启。发现已装入的kexec内核、待切换的根目录、虚拟机或待处理的关机任务时停止。重启命令要求经过固件，保留[系统关机阻止检查](https://www.freedesktop.org/software/systemd/man/latest/systemctl.html#reboot)。若请求失败，会尝试撤销本次选择。
- **HyperOS到Ubuntu**。用有Root权限的文件管理器把`PianoSwitch-Cold-1.2.zip`复制到下载目录，从SukiSU Nova的模块页选择本地ZIP导入。导入只做预检。若管理器声明支持热安装，模块会按[SukiSU Nova的安装脚本](https://github.com/SukiSU-Nova/SukiSU-Nova/blob/c60f21b9e00e35e898f8d21e0612465b76b9beec/userspace/ksud/src/installer.sh)申请立即启用。以管理器的生效提示为准。点击“PianoSwitch · 重启到Ubuntu”的“执行”会立即请求重启。

## 选择与恢复

2026-12-29，开发机的`bootctl status`显示Visor 1.5.7提供单次启动选择。该标志和同一次启动内的变量读回都无法证明选择能跨重启保存。[piano-uefi的说明](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/README.md#L42-L54)指出其固件变量重启后会丢失。[该项目构建Visor时](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/tools/esp/make-esp.sh#L39-L55)另外应用了[单次启动文件补丁](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/tools/esp/visor-oneshot-file.patch)，读取`EFI/visor/oneshot`。版本号相同的Visor可能带有不同补丁。本机尚未确认该文件接口，也未验证变量能否在重启后自动选中目标。PianoSwitch当前不写这个文件。

Android原厂内核没有提供可用的efivarfs写入路径。Visor 1.5.7的[配置读取代码](https://github.com/IO-ZetZor/Visor-BootManager/blob/71a05b5945e37903cfeeaf69c76220fdf5861ac9/src/config/config.c)会继续应用主题的全局选项。模块仅在确认原主题与预期相同后，同目录暂存、同步并替换`EFI/visor/themes/twilight.conf`，设`default=1`、`timeout=5`。卸载后重新只读挂载，检查结果再请求Android正常重启。启动文件和`boot.conf`保持原样。

进入Ubuntu时由systemd服务还原，若在菜单改选Android则由模块的`service.sh`还原。中断或服务未运行时，菜单可能继续预选Ubuntu。此时手动选择所需入口，确认服务恢复主题后再卸载模块。遇到未知主题或不同固件时，停止操作，保留文件。恢复服务只能撤销本工具识别的内容，无法修复断电导致的FAT损坏。

## 把安装包送到Android

普通的本地文件传输即可。已在rescue留有1.0原包的同一台设备还可使用[导出工具](../scripts/export-cold.sh)。它依赖attr、e2fsprogs和util-linux。`sudo bash scripts/export-cold.sh --test "$RESCUE_IMAGE"`只使用本机rescue副本，在临时目录演练并读回。`--rescue`会写入实际rescue卷，要求设备型号、分区标签、大小、文件系统、挂载状态和1.0原包的Android安全标签均匹配。已有目标文件时停止，不会覆盖。

如果已通过上述导出工具传输，在Android中授予MT管理器Root权限后，在一个窗格打开`/mnt/rescue`，另一个窗格打开`/storage/emulated/0/Download`。长按`PianoSwitch-Cold-1.2.zip`选择复制。只复制这一个包。SukiSU Nova的模块页选择从本地安装，然后选下载目录里的ZIP。导入与“执行”分开，点击“执行”前先保存工作。

## 实机检查

2026-12-29从Ubuntu Hall启动后，`menu`在普通用户下返回`hall`，还原服务未发现待撤销的请求。Cold 1.2使用本机四项菜单的只读ESP副本打包。Ubuntu与SukiSU Nova v3.0.0的BusyBox分别通过内存副本测试，覆盖选择、重挂载读回、两端还原、暂存中断、清单不完整、请求冲突、主题变化和引导文件缺失。卸载后FAT检查通过。Ubuntu侧已安装Cold 1.2，并从隔离的只读挂载确认实机四项菜单和主题。GNOME Shell 50.1独立Wayland会话通过菜单顺序、重复打开、停用和重启扩展测试，点击入口后打开原确认窗口，取消后未进入授权。Android侧安装、两端实际重启和还原仍待验证。

`journalctl -b -u piano-cold-restore.service -o cat`区分无待办、已还原Ubuntu临时选择、清理了中断的暂存文件。`journalctl -t piano-switch -o cat`可查Ubuntu写入并读回单次请求的记录，Android端用`logcat -d -s PianoSwitch`检查本次开机日志。日志只说明执行过的步骤，不能单独证明另一系统成功启动。运行只读预检，确认菜单已恢复再移除用户入口或停用服务。
2026-12-28用两项菜单和Cold 1.1在Ubuntu 26.04、Linux 7.4.0-rc2-piano113上完成当前启动环境只读检查和生成包内容检查。ESP副本测试分别使用Ubuntu的BusyBox和[SukiSU Nova v3.0.0所带的ARM64 BusyBox](https://github.com/SukiSU-Nova/SukiSU-Nova/tree/c60f21b9e00e35e898f8d21e0612465b76b9beec/userspace/ksud/bin/aarch64)，两次都通过。测试范围为主题选择和还原，未运行Android的挂载、关机和开机服务。实机已通过手动选菜单往返。SukiSU安装、自动选择及实机还原仍需实际启动确认。
