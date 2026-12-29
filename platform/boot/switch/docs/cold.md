# 正常重启切换Ubuntu和HyperOS

这条路径会关闭正在运行的系统，切换前请保存工作。两端都使用已有的Visor入口，休眠卷、QTEE扩展和实验内核都不参与。Cold 1.3.1适用于小米平板8 Pro、Visor 1.5.7和twilight主题。每次构建只绑定一份完整菜单，默认项为HyperOS。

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

Android安装包为`private/PianoSwitch-Cold-1.3.1.zip`，Ubuntu配套配置保存在`private/cold-1.3.1/`。两份产物只用于生成配置的设备。

测试需要unzip、BusyBox、util-linux、dosfstools和允许本地用户管理自建回环设备的UDisks2。测试仅挂载`/dev/shm`里的镜像副本。GNOME桌面需要[gnome-session-inhibit](https://gnome.pages.gitlab.gnome.org/gnome-session/re02.html)，测试期间暂时阻止桌面抢先挂载，退出时自动解除。可用`BUSYBOX="$BUSYBOX_PATH" bash tests/test-cold.sh "$ESP_IMAGE"`指定Android所用的ARM64程序。

### 安装与预检

先安装Ubuntu端1.3.1，再更新Android模块。旧版Ubuntu服务无法撤销新版请求。升级前请保留原有配套目录，使用包含对应旧提交的PianoCore仓库。Ubuntu端需要sudo、systemd-boot-tools、zenity、pkexec、desktop-file-utils、systemd、util-linux提供的`setpriv`和提供`mv --exchange --no-copy`的GNU coreutils。已经隐藏桌面入口的用户还需要gjs。

| 当前版本 | 需要保留的目录 | 安装命令 |
| --- | --- | --- |
| 首次安装 | 无 | `bash ubuntu/install-cold.sh` |
| 1.1 | `private/cold/` | `bash ubuntu/install-cold.sh --from-1.1` |
| 1.2 | `private/cold-1.2/` | `bash ubuntu/install-cold.sh --from-1.2` |
| 1.3 | `private/cold-1.3/` | `bash ubuntu/install-cold.sh --from-1.3` |
| 1.3.1（仅更新Ubuntu脚本） | `private/cold-1.3.1/` | `bash ubuntu/install-cold.sh --from-1.3.1` |

安装器用Git和tar在临时目录提取旧脚本，逐项比较已安装文件和旧配置。已有完整旧目录时也可用`bash ubuntu/install-cold.sh --previous "$OLD_SWITCH"`指定该目录。安装器用新配置检查当前系统与EFI，在同一文件系统备齐脚本和配置并核对旧目录，整目录交换后启用`piano-cold-restore.service`并安装当前用户的桌面入口。已有的同版服务文件保留不动，新装时在相同目录准备服务文件后改名。安装中断时可用同一命令重试。安装过程不会设置目标或重启。只检查状态可右键桌面入口选择“只检查切换条件”，或运行`sudo /usr/local/lib/piano-switch/cold-hyperos.sh check`。

登录Ubuntu桌面后，可运行`sudo bash tests/test-cold-session.sh`。它在临时关机阻止项生效前、期间和释放后分别执行只读预检，预期依次为通过、被阻止、通过。

同机保留1.2、1.3和1.3.1配套目录时，可运行`bash tests/test-cold-install.sh`。这项测试在普通用户的临时目录中验证新装、旧配置不完整时的中断保护、未知文件保护、整目录交换、重复安装、已有服务不变和新服务中断重试。

两端预检都要求实机的`BOOTAA64.EFI`、`AndroidBoot.efi`、`PianoGunyah.efi`和完整`boot.conf`与打包清单一致，检查常规Ubuntu所需的内核、initrd和设备树是否存在，并核对主题及未完成请求。两个测试入口的独立加载器和资源文件不在这四个绑定文件内。预检失败时保留现状，重新取得当前ESP副本核查。

### GNOME电源菜单

已装Cold的GNOME Shell 50用户可在本目录运行`gjs -m ubuntu/install-power-menu.js`。安装器保留当前用户的其他扩展设置，用原启动器创建电源菜单项，核对内容后从应用列表移除独立图标。新扩展在下次登录加载。当前会话仍可运行`/usr/local/lib/piano-switch/cold-launch.sh`，只检查时加参数`check`。

打开右上角快捷设置，点电源图标，选择“切换到HyperOS…”。入口跟随GNOME的重启权限，确认窗口默认取消。安装器用`NoDisplay=true`隐藏用户级Cold入口，并保留桌面ID，避免收藏栏改用发行版同名命令。要恢复应用列表显示，在本目录运行`cp ubuntu/piano-switch-to-android.desktop "${XDG_DATA_HOME:-$HOME/.local/share}/applications/"`，再停用扩展。请保留用户级文件。

## 两端如何操作

- **Ubuntu到HyperOS**。从电源菜单或应用列表打开“切换到HyperOS”，确认保存工作并完成系统授权。程序以发起切换的用户身份运行`systemctl --check-inhibitors=yes --dry-run reboot`。其他用户的交互会话或阻止关机的应用会在写入启动选择前拦下请求。菜单和启动请求检查通过后，程序按本次启动来源选择HyperOS，读回后以同一用户身份请求systemd正常重启。发现已装入的kexec内核、待切换的根目录、虚拟机或待处理的关机任务时停止。重启命令要求经过固件，保留[系统关机阻止检查](https://www.freedesktop.org/software/systemd/man/latest/systemctl.html#reboot)。若请求失败，会尝试撤销本次选择。
- **HyperOS到Ubuntu**。用有Root权限的文件管理器把`PianoSwitch-Cold-1.3.1.zip`复制到下载目录，从SukiSU Nova的模块页选择本地ZIP导入。导入只做预检。若管理器声明支持热安装，模块会按[SukiSU Nova的安装脚本](https://github.com/SukiSU-Nova/SukiSU-Nova/blob/c60f21b9e00e35e898f8d21e0612465b76b9beec/userspace/ksud/src/installer.sh)申请立即启用。以管理器的生效提示为准。点击“PianoSwitch · 重启到Ubuntu”的“执行”会立即请求重启。

### HyperOS电源菜单

配套的[PianoCore电源菜单扩展](../android/power-menu/)使用LSPosed。按常规方式安装`PianoPower-1.0.1.apk`，只为系统界面`com.android.systemui`启用。待Cold模块生效、系统界面重新加载后，解锁平板，长按电源键，从中央滑块向左滑至提示变蓝并松手。确认窗口默认可以取消。只有确认才会申请本应用的Root权限并调用Cold。向右滑仅显示保留应用暂不可用，上下滑仍由原菜单处理。

## 选择与恢复

| 操作 | 启动选择 | Visor等待 |
| --- | --- | --- |
| 从Cold 1.3.1的Android模块进入Ubuntu | 临时预选第二项Ubuntu | 2秒 |
| 同次Ubuntu会话返回HyperOS | 临时预选第一项HyperOS | 2秒 |
| 手动进入Ubuntu后切换到HyperOS | 写入并读回`LoaderEntryOneShot=hyperos` | 取决于固件是否保留变量。变量失效时仍按原菜单启动 |
| 普通开机 | 保留原菜单 | 使用原倒计时 |

2秒是本项目给用户手动改选的时间。系统关机、固件初始化和目标内核启动仍需各自的时间。Ubuntu服务只有成功还原1.3.1的Ubuntu请求，才会在本次开机的`/run`中创建仅root可用的目录`piano-cold-from-android-1.3.1`，表明另一端已有能还原返回请求的模块。旧版临时选择也能还原，只有1.3.1发出的Ubuntu选择才会产生这个标记。

2026-12-29，开发机的`bootctl status`显示Visor 1.5.7提供单次启动选择。该标志和同一次启动内的变量读回都无法证明选择能跨重启保存。[piano-uefi的说明](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/README.md#L42-L54)指出其固件变量重启后会丢失。[该项目构建Visor时](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/tools/esp/make-esp.sh#L39-L55)另外应用了[单次启动文件补丁](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/tools/esp/visor-oneshot-file.patch)，读取`EFI/visor/oneshot`。版本号相同的Visor可能带有不同补丁。本机尚未确认该文件接口，也未验证变量能否在重启后自动选中目标。PianoSwitch当前不写这个文件。

Android原厂内核没有提供可用的efivarfs写入路径。Visor 1.5.7的[配置读取代码](https://github.com/IO-ZetZor/Visor-BootManager/blob/71a05b5945e37903cfeeaf69c76220fdf5861ac9/src/config/config.c)会继续应用主题的全局选项。两端仅在确认原主题与预期相同后，同目录暂存、同步并替换`EFI/visor/themes/twilight.conf`。临时主题设置`timeout=2`，`default`使用与本机菜单`name`完全相同的入口名称。去Ubuntu时用`default=Ubuntu`，回HyperOS时用`default=HyperOS`。卸载后重新只读挂载，检查结果再请求正常重启。启动文件和`boot.conf`保持原样。

Ubuntu由systemd服务还原，Android由模块的`service.sh`还原。在菜单中改选另一端时，实际启动的系统也能还原。重启请求被拒绝时，发起端仅撤销自己选定的方向。中断或服务未运行时，菜单可能继续保持2秒倒计时。此时手动选择所需入口，确认服务恢复主题后再卸载模块。遇到未知主题时保留文件。引导文件变动会阻止预检和新选择。恢复或取消时仍可撤销内容完全匹配的临时主题。恢复服务只能撤销本工具识别的内容，无法修复断电导致的FAT损坏。

## 把安装包送到Android

普通的本地文件传输即可。已在rescue留有1.0原包的同一台设备还可使用[导出工具](../scripts/export-cold.sh)。它依赖attr、e2fsprogs和util-linux。`sudo bash scripts/export-cold.sh --test "$RESCUE_IMAGE"`只使用本机rescue副本，在临时目录演练并读回。`--rescue`会写入实际rescue卷，要求设备型号、分区标签、大小、文件系统、挂载状态和1.0原包的Android安全标签均匹配。已有目标文件时停止，不会覆盖。

如果已通过上述导出工具传输，在Android中授予MT管理器Root权限后，在一个窗格打开`/mnt/rescue`，另一个窗格打开`/storage/emulated/0/Download`。长按`PianoSwitch-Cold-1.3.1.zip`选择复制。若同目录还有`PianoPower-1.0.1.apk`，也将它复制到下载目录，交给Android安装器打开。`export-cold.sh`只导出ZIP。SukiSU Nova的模块页选择从本地安装，然后选下载目录里的ZIP。导入与“执行”分开，点击“执行”前先保存工作。

## 隔离验证Visor选择

在本机四项菜单的只读ESP副本上，用QEMU 10.2.1的ARM64虚拟平台和Ubuntu提供的EDK II启动原有`BOOTAA64.EFI`。每次从同一份副本开始，只在内存盘内替换`EFI/visor/themes/twilight.conf`。启动前核对所用文件和ZIP内容相同，来宾只接入这一块只读盘。观察到的菜单如下。

| 主题 | 高亮入口 | 初始倒计时 |
| --- | --- | --- |
| 原主题 | HyperOS | 15秒 |
| 1.3.1的`ubuntu-theme.conf` | Ubuntu | 2秒 |
| 1.3.1的`hyperos-theme.conf` | HyperOS | 2秒 |

Ubuntu方向到达Piano加载器对ABL设备树的检查，虚拟平台缺少本机交接信息，随后进入Visor恢复界面。HyperOS方向出现小米图标后报告同步异常。测试能证明所绑定Visor程序的菜单选择与倒计时，实机的系统启动、开机服务还原与总耗时仍需分别验证。

## 实机检查

2026-12-29从Ubuntu Hall启动后，`menu`在普通用户下返回`hall`，还原服务未发现待撤销的请求。Cold 1.3.1使用本机四项菜单的只读ESP副本打包。Ubuntu与SukiSU Nova v3.0.0的BusyBox分别通过内存副本测试，覆盖双向选择、重挂载读回、两端还原、旧版请求、分方向取消、暂存中断、清单不完整、请求冲突、主题变化和引导文件缺失。卸载后FAT检查通过。GNOME Shell 50.1独立Wayland会话通过菜单顺序、重复打开、停用和重启扩展测试，点击入口后打开原确认窗口，取消后未进入授权。Android侧安装、两端实际重启和还原仍待验证。

`journalctl -b -u piano-cold-restore.service -o cat`可查看还原方向、清理暂存文件或没有待办的记录。`journalctl -t piano-switch -o cat`可查Ubuntu写入并读回单次请求的记录，Android端用`logcat -d -s PianoSwitch`检查本次开机日志。日志只说明执行过的步骤，不能单独证明另一系统成功启动。运行只读预检，确认菜单已恢复再移除用户入口或停用服务。
2026-12-28用两项菜单和Cold 1.1在Ubuntu 26.04、Linux 7.4.0-rc2-piano113上完成当前启动环境只读检查和生成包内容检查。ESP副本测试分别使用Ubuntu的BusyBox和[SukiSU Nova v3.0.0所带的ARM64 BusyBox](https://github.com/SukiSU-Nova/SukiSU-Nova/tree/c60f21b9e00e35e898f8d21e0612465b76b9beec/userspace/ksud/bin/aarch64)，两次都通过。测试范围为主题选择和还原，未运行Android的挂载、关机和开机服务。实机已通过手动选菜单往返。SukiSU安装、自动选择及实机还原仍需实际启动确认。
