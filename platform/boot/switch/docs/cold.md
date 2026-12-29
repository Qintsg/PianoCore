# 正常重启切换Ubuntu和HyperOS

这条路径会关闭正在运行的系统，切换前请保存工作。两端都使用已有的Visor入口，休眠卷、QTEE扩展和实验内核都不参与。当前支持范围限定为小米平板8 Pro、Visor 1.5.7、HyperOS在前且默认、Ubuntu在后、twilight主题和已合并Gunyah的Ubuntu入口。其他布局需要重新评估。

## 在Ubuntu上准备

从`platform/boot/switch`执行。需要mtools、zip、unzip、BusyBox、util-linux、dosfstools、sudo以及当前设备的512MiB ESP普通镜像文件。请使用未挂载时取得的离线副本。`ESP_IMAGE`指向副本，不能指向块设备。脚本依据[模板](../scripts/visor-piano.conf.in)逐项核对菜单、启动文件和主题，生成本机配置。产物放在`private/`，不应分享给其他设备。

```sh
make cold ESP_IMAGE="$ESP_IMAGE" ROOT_PARTUUID="$(lsblk -dnro PARTUUID /dev/disk/by-partlabel/sunuefi_root)"
bash tests/test-cold.sh "$ESP_IMAGE"
```

测试需要可用的非交互式sudo权限，复制镜像到`/dev/shm`后使用loop挂载副本，检查替换和两端撤销、暂存中断、启动请求冲突、未知主题和缺少引导文件。它不会写实机EFI分区。可用`BUSYBOX`指定Android所用的ARM64可执行文件，例如`BUSYBOX="$BUSYBOX_PATH" bash tests/test-cold.sh "$ESP_IMAGE"`。测试用普通用户运行该文件，使用sudo绑定和释放回环设备、挂载和卸载副本。

在本机安装桌面入口前需有systemd-boot-tools、zenity、pkexec、desktop-file-utils和systemd。执行`bash ubuntu/install-cold.sh`。安装器先核对现有同名文件，在临时目录用完整的新配置检查EFI与当前系统，通过后才安装文件，启用`piano-cold-restore.service`，最后安装当前用户的桌面入口。从旧版升级可运行`bash ubuntu/install-cold.sh --previous "$OLD_SWITCH"`，旧目录须包含与在用文件一致的源码和`private/cold/`配置。只检查状态可右键桌面入口选择“只检查切换条件”，或运行`sudo /usr/local/lib/piano-switch/cold-hyperos.sh check`。

## 两端如何操作

- **Ubuntu到HyperOS**。在应用列表点“切换到HyperOS”，确认保存工作并完成系统授权。程序核对当前菜单及单次启动请求，写入`LoaderEntryOneShot=hyperos`并读回，然后请求systemd正常重启。发现已装入的kexec内核、待切换的根目录、虚拟机或待处理的关机任务时停止。重启命令要求经过固件，保留[系统关机阻止检查](https://www.freedesktop.org/software/systemd/man/latest/systemctl.html#reboot)。若请求失败，会尝试撤销本次选择。
- **HyperOS到Ubuntu**。用有Root权限的文件管理器把`PianoSwitch-Cold-1.1.zip`复制到下载目录，从SukiSU Nova的模块页选择本地ZIP导入。开发设备已将包放在`/mnt/rescue/`。导入只做预检。若管理器声明支持热安装，模块会按[SukiSU Nova的安装脚本](https://github.com/SukiSU-Nova/SukiSU-Nova/blob/c60f21b9e00e35e898f8d21e0612465b76b9beec/userspace/ksud/src/installer.sh)申请立即启用。以管理器的生效提示为准。点击“PianoSwitch · 重启到Ubuntu”的“执行”会立即请求重启。

## 选择与恢复

2026-12-29，开发机的`bootctl status`显示Visor 1.5.7提供单次启动选择。该标志和同一次启动内的变量读回都无法证明选择能跨重启保存。[piano-uefi的说明](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/README.md#L42-L54)指出其固件变量重启后会丢失。[该项目构建Visor时](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/tools/esp/make-esp.sh#L39-L55)另外应用了[单次启动文件补丁](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/tools/esp/visor-oneshot-file.patch)，读取`EFI/visor/oneshot`。版本号相同的Visor可能带有不同补丁。本机尚未确认该文件接口，也未验证变量能否在重启后自动选中目标。PianoSwitch当前不写这个文件。

Android原厂内核没有提供可用的efivarfs写入路径。Visor 1.5.7的[配置读取代码](https://github.com/IO-ZetZor/Visor-BootManager/blob/71a05b5945e37903cfeeaf69c76220fdf5861ac9/src/config/config.c)会继续应用主题的全局选项。模块仅在确认原主题与预期相同后，同目录暂存、同步并替换`EFI/visor/themes/twilight.conf`，设`default=1`、`timeout=5`。卸载后重新只读挂载，检查结果再请求Android正常重启。启动文件和`boot.conf`保持原样。

进入Ubuntu时由systemd服务还原，若在菜单改选Android则由模块的`service.sh`还原。中断或服务未运行时，菜单可能继续预选Ubuntu。此时手动选择所需入口，确认服务恢复主题后再卸载模块。遇到未知主题或不同固件时，停止操作，保留文件。恢复服务只能撤销本工具识别的内容，无法修复断电导致的FAT损坏。

## 把安装包送到Android

普通的本地文件传输即可。已在rescue留有1.0原包的同一台设备还可使用[导出工具](../scripts/export-cold.sh)。它依赖attr、e2fsprogs和util-linux。`sudo bash scripts/export-cold.sh --test "$RESCUE_IMAGE"`只使用本机rescue副本，在临时目录演练并读回。`--rescue`会写入实际rescue卷，要求设备型号、分区标签、大小、文件系统、挂载状态和1.0原包的Android安全标签均匹配。已有目标文件时停止，不会覆盖。

Android中用MT管理器授予Root后，在一个窗格打开`/mnt/rescue`，另一个窗格打开`/storage/emulated/0/Download`。长按`PianoSwitch-Cold-1.1.zip`选择复制。只复制这一个包。SukiSU Nova的模块页选择从本地安装，然后选下载目录里的ZIP。导入与“执行”分开，点击“执行”前先保存工作。

## 实机检查

`journalctl -b -u piano-cold-restore.service -o cat`区分无待办、已还原Ubuntu临时选择、清理了中断的暂存文件。`journalctl -t piano-switch -o cat`可查Ubuntu写入并读回单次请求的记录，Android端用`logcat -d -s PianoSwitch`检查本次开机日志。日志只说明执行过的步骤，不能单独证明另一系统成功启动。运行只读预检，确认菜单已恢复再移除用户入口或停用服务。
2026-12-28在Ubuntu 26.04、Linux 7.4.0-rc2-piano113上完成当前启动环境只读检查和生成包内容检查。ESP副本测试分别使用Ubuntu的BusyBox和[SukiSU Nova v3.0.0所带的ARM64 BusyBox](https://github.com/SukiSU-Nova/SukiSU-Nova/tree/c60f21b9e00e35e898f8d21e0612465b76b9beec/userspace/ksud/bin/aarch64)，两次都通过。测试范围为主题选择和还原，未运行Android的挂载、关机和开机服务。实机已通过手动选菜单往返。SukiSU安装、自动选择及实机还原仍需实际启动确认。
