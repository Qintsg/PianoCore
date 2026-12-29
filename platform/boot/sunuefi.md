# 保留Ubuntu和HyperOS迁移到SunUEFI

开发机使用[Visor双系统菜单](README.md)，已有512MiB的`sunuefi_esp`和256GiB的`sunuefi_root`。保留现有系统时，无需重新分区。不要在SunUEFI助手里执行「安装所选镜像」。[上游安装流程](https://github.com/slwyts/Project-SunUEFI/blob/e3aa4dc18137fa21283641b35eedfa3d85549acf/docs/user/install-from-artifact.md)会写入启动分区和根分区，覆盖现有菜单和Ubuntu文件。

## 换引导前需要解决的问题

### Android的启动入口

在确认活动槽BOOT已移除旧选择器前，不要在[安装助手](https://github.com/slwyts/Project-SunUEFI/blob/e3aa4dc18137fa21283641b35eedfa3d85549acf/docs/devel/boot/android-module.md#L7-L11)时按音量＋安装引导，也不要点「维护」里的「重新安装引导」。[安装脚本](https://github.com/slwyts/Project-SunUEFI/blob/e3aa4dc18137fa21283641b35eedfa3d85549acf/android/module/customize.sh#L35-L42)和[维护操作](https://github.com/slwyts/Project-SunUEFI/blob/e3aa4dc18137fa21283641b35eedfa3d85549acf/android/module/manager.sh#L181-L188)都能在写入系统镜像之前改写活动槽BOOT。

2026-12-29检查留存的Android内核，找到一次`PIANO-UEFI-SEL1`。[piano-uefi打包工具](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/tools/pack.py#L69-L96)会把内核入口改到自己的选择器。[SunUEFI的识别逻辑](https://github.com/slwyts/Project-SunUEFI/blob/e3aa4dc18137fa21283641b35eedfa3d85549acf/android/native/piano-boot-repack.c#L227-L238)按`SUNUEFI-SPLITv1`查找自己的包装记录。即使它接受内核格式，也不能据此认定它能移除旧选择器。

另用SunUEFI的[原版工具](https://github.com/slwyts/Project-SunUEFI/blob/e3aa4dc18137fa21283641b35eedfa3d85549acf/android/native/piano-boot-repack.c#L1135-L1152)对[小米中国版更新包](switch/docs/qtee.md#trustzone的休眠恢复通知)`OS4.0.5.0.XPYCNXM`中的`boot.img`执行`piano-boot-repack probe --input boot.img`。这份96MiB的文件使用v4头，工具返回`FILE_PROBED`、`wrapped=false`和`avb_hash_matches=true`。工具未识别到SunUEFI包装，[AVB描述符指定的BOOT数据](https://github.com/slwyts/Project-SunUEFI/blob/e3aa4dc18137fa21283641b35eedfa3d85549acf/android/native/piano-boot-repack.c#L163-L177)与记录的摘要相符。该检查无法确认设备是否信任这份镜像，也无法判断实机两槽的内容。

迁移前须确认活动槽，分别核对两个槽的完整原厂BOOT与各自的系统版本，并在平板以外保留现有`boot_a`、`boot_b`和整个ESP的可恢复副本。旧安装器[可能在ESP保存原厂镜像](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/tools/inject/update-binary#L74-L98)，路径为`piano/stock/boot_a.img.gz`或`piano/stock/boot_b.img.gz`。本次未读取实机两槽的BOOT和ESP中的备份。不要把两套选择器叠装。

保留现有启动文件时，禁止使用旧项目的[`uninstall-clean`](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/README.md#L22-L34)，它会在满足回收条件时删除ESP。普通`uninstall`保留ESP，但会[检查两个槽](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/tools/inject/update-binary#L199-L225)并[改写带有旧选择器的BOOT](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/tools/inject/update-binary#L296-L318)。两槽都移除后，原来的Visor菜单即使仍在ESP上，也需要对应引导器才能进入。

旧Visor菜单的[AndroidBoot.efi](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/uefi/pianoPkg/Application/AndroidBoot/AndroidBoot.c#L125-L144)要求piano-uefi选择器提供`PIANO_HANDOFF`。在SunUEFI菜单里启动Android时，[固件卷中的同名程序](https://github.com/slwyts/Project-SunUEFI/blob/e3aa4dc18137fa21283641b35eedfa3d85549acf/docs/devel/boot/unixnu-and-android-boot.md#L25-L44)读取合体BOOT选择器提供的`SUNUEFI-ANDRv1`记录。保留原ESP只能保留旧菜单文件，无法为它补上交接记录。

### Ubuntu启动文件

离线解开SunUEFI[构建52416562940](https://github.com/slwyts/Project-SunUEFI/actions/runs/52416562940)的`SunUEFI-ESP-debian-gnome`产物，检查了`esp-e3aa4dc1.sparse.img`。两套系统都使用`EFI/BOOT/BOOTAA64.EFI`，该路径在开发机启动报告中对应Visor，在这份镜像中对应systemd-boot 263-1。

镜像中的`loader/entries/`启动项加载Linux 7.3.11、配套initrd和`board.dtb`，依赖`rdinit=/pianoinit`和`piano.root=LABEL=PIANOROOT`。本机[Ubuntu入口](switch/scripts/visor-piano.conf.in)按根分区PARTUUID启动。迁移时需要独立的Ubuntu启动项，保留本机内核、匹配的initrd和根分区参数。

2026-12-29用mtools从本机只读ESP副本中取出常规Ubuntu入口使用的三个文件，在内存目录检查。下列结果只适用于常规入口。Ubuntu Hall另用独立的initrd和设备树。

| 常规入口文件 | 离线检查结果 |
| --- | --- |
| `EFI/piano/Image` | 与`linux-image-7.4.0-rc2-piano113`（`7.4.0~rc2-113.1`）中的内核逐字节相同。`llvm-readobj --file-header`识别为ARM64 EFI应用 |
| `EFI/piano/initrd.img` | 用3cpio提取的`init`和`usr/libexec/piano/piano-physical-platform`分别与仓库的[早期入口](../../packaging/piano-device-support/usr/lib/dracut/modules.d/99piano/init)和[平台检查](../../device/platform/piano-physical-platform)逐字节相同 |
| `EFI/piano/piano.dtb` | 用`fdtget -l`分别检查本机文件和发行包中的`piano-boot.dtb`，两份静态树都没有`/hypervisor`。两者的根节点兼容串均包含`xiaomi,piano`和`qcom,sm8750` |

这些检查无法验证SunUEFI在启动时交给Linux的最终设备树。

### Gunyah虚拟化

现有[PianoGunyah入口](../virtualization/gunyah/)依赖piano-uefi传递的设备树。此前按需加载驱动后曾创建`/dev/gunyah`。2026-12-29从Ubuntu Hall启动后，平台设备上报`qcom,gunyah-hypervisor`。检查时`gunyah_rsc_mgr`未加载，尚无`/dev/gunyah`，未启动来宾验证。

用`fdtget`核对SunUEFI镜像的`board.dtb`，其中包含`/hypervisor/gunyah-resource-mgr@0`，其`compatible`为`gunyah-resource-manager`，`status`为`disabled`。

不能直接换用这份`board.dtb`。它的`/hypervisor`兼容串只有`gunyah-hypervisor`。[dracut入口](../../packaging/piano-device-support/usr/lib/dracut/modules.d/99piano/init#L13-L17)与[内存启动入口](../../initramfs/prepare-ubuntu#L62-L66)都在启动systemd前执行[平台检查](../../device/platform/piano-physical-platform#L38-L44)。只要存在尚未遮蔽的`/hypervisor`，检查就要求兼容串包含`qcom,gunyah-hypervisor`，且本次主域VMID为3。即使资源管理器处于禁用状态，父节点不符仍可能使Ubuntu在进入桌面前停止启动。

SunUEFI通过[EFI设备树修正协议](https://github.com/slwyts/Project-SunUEFI/blob/e3aa4dc18137fa21283641b35eedfa3d85549acf/uefi/components/product-handoff/PianoDeviceTreeFixup.c#L57-L74)调用[资源填充函数](https://github.com/slwyts/Project-SunUEFI/blob/e3aa4dc18137fa21283641b35eedfa3d85549acf/uefi/core/product/PianoProductBootObjects.c#L30-L61)。资源管理器节点缺失时函数直接返回。对于这份`board.dtb`，取得本次启动的资源后才会更新资源和中断、补上VMID。缺少有效资源时，固件将资源管理器标为禁用。两条路径都保留父节点原有的兼容串。

当前[Ubuntu内核](https://github.com/yzddmr6/linux-sm8750/blob/e87020348141086978e542fcd9661fbf4359e82a/drivers/virt/gunyah/rsc_mgr.c#L996-L1007)优先读取Gunyah信息区，只有返回`-ENOENT`才查设备树。这条[设备树路径](https://github.com/yzddmr6/linux-sm8750/blob/e87020348141086978e542fcd9661fbf4359e82a/drivers/virt/gunyah/rsc_mgr.c#L840-L878)会[遍历全部子节点](https://github.com/yzddmr6/linux-sm8750/blob/e87020348141086978e542fcd9661fbf4359e82a/drivers/of/base.c#L874-L886)，未检查节点启用状态。适配时需要在配套内核和设备树中一并处理节点声明和禁用检查，参见[SunUEFI的内核补丁](https://github.com/slwyts/Project-SunUEFI/blob/e3aa4dc18137fa21283641b35eedfa3d85549acf/patches/linux/7.3/0429-LOCAL-gunyah-dt-availability.patch)。两处都没有有效资源时Ubuntu应能正常启动，虚拟化保持关闭。

只有信息区读取成功的分支会登记[休眠恢复通知](https://github.com/yzddmr6/linux-sm8750/blob/e87020348141086978e542fcd9661fbf4359e82a/drivers/virt/gunyah/rsc_mgr.c#L908-L955)。通过设备树获得资源时，还需验证恢复后如何重新取得当次有效的资源和中断。冷启动出现`/dev/gunyah`无法证明虚拟机能随Ubuntu休眠恢复。

## 验证和恢复

1. 准备另一台电脑，确保平板进入原厂Fastboot后能从电脑恢复BOOT和ESP。上游支持[将固件临时载入内存](https://github.com/slwyts/Project-SunUEFI/blob/e3aa4dc18137fa21283641b35eedfa3d85549acf/docs/user/temporary-boot.md)，固件设置和Linux仍有可能写盘。临时镜像不含Android内核，也不会给现有ESP添加Ubuntu入口。重启回原BOOT只能验证原有路径，仍需单独验证SunUEFI合体BOOT能否启动HyperOS。
2. 核对固件交接后的设备树能否通过实际initrd中的平台检查。资源有效时应保留本次主域身份，资源缺失时也须能通过早期启动检查，不能写入固定VMID。实机验证须覆盖HyperOS、Ubuntu桌面、触控、挂起唤醒、虚拟机启动和两套系统的返回路径。保留原菜单及原厂启动路径的恢复副本，直到上述检查完成。
3. [PianoSwitch正常切换](switch/docs/cold.md)依赖Visor菜单和主题。SunUEFI的[启动选择](https://github.com/slwyts/Project-SunUEFI/blob/e3aa4dc18137fa21283641b35eedfa3d85549acf/docs/devel/boot/linux-next-boot.md)会持续生效，迁移需要另行适配目标选择和恢复默认项的行为。保留应用仍需[Android早期存储授权](switch/docs/qtee.md)。
