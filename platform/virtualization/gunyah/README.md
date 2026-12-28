# 小米平板8 Pro的Gunyah引导入口

## 本机状态

2026-12-28已合并实机菜单。默认项仍为`HyperOS`，`Ubuntu`直接调用已启动过的`EFI/tools/PianoGunyah.efi`。原内核、initrd和静态设备树保留。卸载后读回确认菜单仅两项，FAT只读检查通过。

2026-12-27在Project Silicium 1.00、Visor 1.5.7和Ubuntu内核`7.4.0-rc2-piano113`上检查。加载`gunyah`后，内核记录`Running under Gunyah hypervisor 51/v1`。加载`gunyah_rsc_mgr`返回`ENODEV`，没有生成`/dev/gunyah`。GunyahVM 1.8.0检测到Piano，资源表为空。

[本机内核的RM初始化](https://github.com/yzddmr6/linux-sm8750/blob/e87020348141086978e542fcd9661fbf4359e82a/drivers/virt/gunyah/rsc_mgr.c)先读Gunyah信息区，找不到资源时再读设备树。当时磁盘上的`piano.dtb`和原始FDT都缺少`/hypervisor`。Android的vendor_boot静态树也缺少可用的RM。Linux用户空间对部分设备树节点的遮蔽无法解释原始FDT也缺少该节点的现象。

## 引导过程

1. [Piano启动选择器](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/selector/boot.c)在进入UEFI前将高通引导程序ABL提供的设备树地址保留在`PIANO_HANDOFF`。本机`AndroidBoot.efi`读取该地址的指令和标记与源码吻合。
2. Visor为`Ubuntu`注册原有initrd并启动`EFI/tools/PianoGunyah.efi`。启动参数省去`dtb=`，让内核读取EFI配置表中的设备树。
3. [loader.c](loader.c)核对UEFI保留内存范围、选择器交接标记、设备树长度和initrd协议。它从同一个EFI卷读取原`piano.dtb`，不修改Android原树。
4. [transfer.c](transfer.c)用libfdt提取同一RM节点的两个64位队列标识、两组三单元GIC中断和本机主域VMID。VMID须符合本机initramfs要求的3。中断控制器引用使用Linux树的值。仅在内存副本里建立`/hypervisor`及两个子节点，保留Linux自己的内存、外设和启动配置。[SunUEFI的Piano实现](https://github.com/slwyts/Project-SunUEFI/blob/62434e5ebb1a2cdbc0ecaa6193fab34347402c5b/uefi/core/product/PianoProductBootObjects.c)同样要求当次启动的资源。
5. 合并成功后通过EFI配置表启动同卷`EFI/piano/Image`。若校验失败则返回引导器。内核接管后仍可能出现启动故障。

资源标识可能跨启动变化。样本和上次启动的资源不能写入实机静态树。若当前引导器没有留下有效的原厂FDT、内存布局改变或固件未分配RM队列，该入口会拒绝继续。即使内核创建了设备节点，资源管理器还需要允许分配来宾VMID、内存和虚拟CPU。

## 离线构建

在ARM64 Ubuntu 26.04上使用gcc、binutils、make、git、curl、apt、cpio、gzip和GunyahVM 1.8.0。以普通用户在本目录运行`./build.sh 输入目录`。输入目录必须由设备所有人准备，包含以下原始文件。

| 文件 | 来源 |
| --- | --- |
| `piano.dtb` | 当前EFI卷里的`EFI/piano/piano.dtb` |
| `live.dtb` | 本次Ubuntu启动的`/sys/firmware/fdt`副本 |
| `a/dtb` | 用Android的unpack_bootimg从本机vendor_boot_a提取的设备树 |

构建脚本在临时目录解包GNU-EFI 4.0.0-1、musl-dev 1.2.5-3build1、libfdt 1.7.2和固定提交的交接头文件与SunUEFI样本。输入可能带有设备标识，放在`private/`下。合并测试只在内存进行。若运行时树已经含有资源，测试会检查GunyahVM能读取它，并拒绝再次注入。

`private/PianoGunyah.efi`是本地构建结果。[预编译程序](prebuilt/PianoGunyah.efi)由本目录源码生成，出错时会提示从Visor选择HyperOS。该构建已通过设备树交接检查，未写入平板。依赖许可见[licenses](licenses/)。构建不安装、不改菜单。

[实机在用的EFI与对应源码](https://github.com/Qintsg/PianoCore/tree/532ff9a9d78a95c4126c5783f55f1e20856e2bd6/platform/virtualization/gunyah/)保存在提交`532ff9a`。2026-12-28在上述环境重建过该提交，生成文件与EFI卷中的程序逐字节一致。从仓库根目录运行以下命令，将归档版本提取到独立目录，保留当前构建。

```sh
mkdir -p out
build=$(mktemp -d out/gunyah.XXXXXXXX) && git show 532ff9a:platform/virtualization/gunyah/prebuilt/PianoGunyah.efi > "$build/PianoGunyah.efi"
```

## 验证范围

`./smoke.sh --prepare`检查运行组件并生成临时来宾initramfs。构建脚本只执行这一项。Ubuntu已能读取运行时设备树中的RM节点，之前通过GunyahVM加载驱动后已创建过`/dev/gunyah`。每次开机驱动按需加载。GunyahVM 1.8.0此前在9216MiB来宾的`MEM_ACCEPT`阶段收到`0x9 MAP_FAILED`。宿主取得资源与来宾完成启动是两项独立的测试。

`./smoke.sh --run`会尝试加载模块并启动真实来宾，需单独决定是否运行。脚本检查固件资源、物理平板识别和设备权限，用包内crosvm和ARM64内核运行1个虚拟CPU、1GiB内存的临时来宾，不连接磁盘和网络。通过条件是来宾用户空间经串口返回`PIANO_GUEST_RUNNING aarch64`及内核版本，测试进程正常退出。本次只验证了准备阶段。

## 恢复入口

当前菜单只有一个Ubuntu入口。若实机在用的程序提示选择原Ubuntu入口，请在Visor手动选择HyperOS。重新选择Ubuntu仍会进入同一个EFI程序。要恢复直接引导Linux，请从独立恢复环境启动，使用同一台设备保存的旧菜单与对应的内核、initrd和设备树。核对根分区标识、文件路径和引导参数，保留可独立启动的恢复环境。仓库不包含任何设备的原始菜单或分区备份。
