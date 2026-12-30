# 小米平板8 Pro实现记录

[项目首页](../../README.md) · [代码目录和验证方法](../README.md) · [切换器使用说明](../boot/switch/docs/cold.md)

## 测试环境

开发设备为BOE屏小米平板8 Pro（`piano`）。Ubuntu 26.04使用`7.4.0-rc2-piano113`，Android 17的A槽原厂内核为6.6.118。Visor版本为1.5.7。下文的实机结果限于这一组合，其他屏幕、容量、固件和启动布局需分别确认。

## 2026-12-27 · 外设与固件

| 部件 | 实机结果 | 相关实现 |
| --- | --- | --- |
| 显示与图形 | BOE面板运行于3200×2136、120Hz。GNOME使用Adreno 830和Mesa 26.2.6 | [发行版支持表](../../docs/UBUNTU.md#硬件支持) |
| 视频与NPU | Iris对H.264、H.265分别完成硬件编解码，均输出557帧。`npu-demo`用HTP0完成推理 | [上游设备包](../../device/) |
| 无线与触控笔 | WCN7860的Wi-Fi和蓝牙可用。蓝牙鼠标与焦点触控笔Pro可同时连接，笔有独立的输入设备 | [蓝牙和笔服务](../devices/input/) |
| 键盘与触控板 | Nanosic WN8030键盘正常输入，首次滑动后登记触控板。原厂认证成功过一次，自动重连认证仍有故障 | [键盘记录](../devices/) |
| 红外与时钟 | 活动桌面用户能查询发射、载波与占空比能力，未发射信号。PMIC时钟年份异常，chrony完成网络校时 | [红外能力检查](../devices/input/#内置红外) |
| 声音、相机与传感器 | PipeWire登记扬声器和内置麦克风，前后摄服务有出帧记录，加速度计和环境光有读数 | [传感器说明](../../device/sensors/README.zh-CN.md) |

**触控笔。** BlueZ曾在内核创建HID输入设备前就报告连接完成。M80p吸附时还出现过无线槽位耗尽。笔服务增加[HID就绪通知](../devices/input/73-piano-pen-ready.rules)，仅在笔座确认同一支已配对的笔且槽位耗尽时尝试重连一次。重新连接后能观察到`hid_xiaomi`、`Piano Focus Pen Pro`和FE12通知。用户确认部分应用能点击，Codex仍有部分区域只响应移动。设备登记和应用处理点击分开验证。

**认证和指纹。** 键盘与触控板的输入路径在工作。本次回到Ubuntu后，`piano-keyboard-auth.service`注册RPMB监听器仍返回`0xffffff9d`。侧边指纹在Ubuntu的fprintd中没有可用设备。[指纹记录](../devices/fingerprint/)列出了Android驱动依赖和Ubuntu验证条件。

## 2026-12-27至28 · Gunyah与启动菜单

原始Linux设备树缺少Gunyah资源管理器信息。内核能发现虚拟机监控程序，资源管理器仍无法绑定。[PianoGunyah.efi](../virtualization/gunyah/)在每次启动时读取原厂引导器留下的设备树，将本次资源交给Linux，沿用现有内核和initrd。

- **实机启动。** 独立入口启动验证后，把引导程序合入Ubuntu入口。Visor菜单只保留默认HyperOS和Ubuntu。运行时设备树可见资源管理器及主域，按需加载驱动后曾出现`/dev/gunyah`。
- **离线重建。** 用本机设备树副本和同型号参考树验证交接。[实机版本](../virtualization/gunyah/README.md#离线构建)从提交`532ff9a`重建，与在用程序一致。更新恢复提示的构建只完成离线验证。仓库另外收录[GunyahVM 1.8.0的ARM64来宾固件](../virtualization/edk2/)，来宾磁盘及变量留在本机。
- **来宾启动。** 一台9216MiB来宾在`MEM_ACCEPT`阶段收到`0x9 MAP_FAILED`。内存规整后复测结果相同。1GiB来宾的[检查脚本](../virtualization/gunyah/smoke.sh)已完成准备阶段，尚未取得来宾用户空间的串口结果。

## 2026-12-28 · 正常重启切换

HyperOS和Ubuntu均可通过手动点选Visor菜单进入。最近一次往返两端都是手选，不能用来判断自动选择是否生效。

| 环节 | 已做的工作 | 验证结果 |
| --- | --- | --- |
| [Ubuntu桌面入口](../boot/switch/ubuntu/) | 右键提供只读预检，确认切换后使用Visor支持的单次启动变量 | 入口已安装，预检通过，恢复服务已启用。未发起实际重启 |
| [Android模块](../boot/switch/android/cold/) | `PianoSwitch-Cold-1.1.zip`导入时预检，用户执行后才请求重启到Ubuntu | 本机包已生成并在rescue读回，保留Android文件标签。尚未在Android导入该版本 |
| [临时选择和还原](../boot/switch/runtime/cold-theme.sh) | Android通过Visor主题临时预选Ubuntu，两端开机均可撤销 | 在真实EFI副本上以Ubuntu和SukiSU Nova v3.0.0的BusyBox分别测试通过 |
| [异常处理](../boot/switch/tests/test-cold.sh) | 已有启动请求、引导文件缺失、未知主题和写入中断 | 副本测试拒绝冲突，保留未知内容，能够清理已知暂存文件。卸载后FAT检查通过 |

正常重启会关闭应用。判断自动往返是否成功，需要同时看到发起端读回目标、固件自动选择、目标系统完成启动以及菜单恢复。单次服务退出成功只说明服务完成了当次工作。检查入口和日志位置见[切换说明](../boot/switch/docs/cold.md)。

### 2026-12-29 · 四项启动菜单

Visor 1.5.7在本次启动报告中依次列出HyperOS、Ubuntu、Ubuntu Auth和Ubuntu Hall，实际选中第四项。Ubuntu仍使用`7.4.0-rc2-piano113`，还原服务没有发现待撤销的请求。[Cold 1.2](../boot/switch/docs/cold.md#实机检查)已用本机只读EFI副本打包。Ubuntu和SukiSU Nova的BusyBox在内存副本上均通过选择、撤销和冲突检查。从Android返回时目标仍为第二项常规Ubuntu。实机自动往返待验证。

### 2026-12-29 · 电源菜单与切换时间

[Cold 1.3.1](../boot/switch/docs/cold.md#选择与恢复)给主动选择留出2秒手动改选时间。Ubuntu只有在本次启动成功撤销新版Android请求后才使用2秒返回路径。按原菜单进入Ubuntu时保留单次启动变量。两个方向和旧版请求均通过内存副本的还原测试。[隔离启动本机Visor](../boot/switch/docs/cold.md#隔离验证visor选择)时，两个按名称选择的入口各显示2秒倒计时，原主题显示15秒。实机总用时尚未测量。

GNOME Shell 50.1的独立Wayland会话中，电源菜单能打开Cold确认框，取消后没有发起授权。用户级桌面文件隐藏独立图标，保留原有菜单ID。

[HyperOS电源菜单](../boot/switch/android/power-menu/)按系统界面加载小米插件的路径接入。已核对HyperOS 4.0.6.0.XPYCNXM的原厂滑块和触摸处理，四组尺寸的方向判定测试及APK签名验证通过。Android的实际加载、触摸和授权流程尚未实测。

## 2026-12-28至30日 · 交替休眠

### 独立存储和早期映射

| 环境 | 结果 |
| --- | --- |
| Ubuntu实机 | `/var/lib/piano/hibernate/`有两个各16GiB的预留文件，权限0600。当前`resume`为`0:0`，只启用zram |
| Android实机 | Space 1.2的A槽报告确认`/data/piano-switch/hyperos.img`已固定16GiB。两次查询均为241段，移动计数为0。尚未启用为交换区 |
| 临时F2FS卷 | 513段的固定文件在卸载后按只读映射重建，加密卷解锁后511处样本均一致 |
| 临时ext4卷 | 卸载后按3段重建，只读验证密文并识别交换区，拒绝损坏的验证树 |
| 临时加密卷 | 两套独立LUKS2卷完成身份检查。并发读写在暂停期间等待，恢复原映射后继续，拒绝路径另行验证 |

两个系统各自预留空间，尚未将任何实机文件启用为恢复卷。Ubuntu中的`hyperos.img`是早期双文件实验的预留空间，与Android内部的同名文件分开。测试输入、依赖和边界见[实验方法](../boot/switch/docs/tests.md)。

### 2026-12-30 · 两个加密文件交替恢复

[ARM64离线实验](../boot/switch/docs/tests.md#两个arm64会话交替休眠)使用QEMU 10.2.1和发行包中的`7.4.0-rc2-piano113`。同一个临时ext4镜像里有两个256MiB的LUKS2文件。首次完整测试分别得到3段和2段。准备完成后卸载ext4，两套Linux会话先后写出休眠镜像，再分别启动新内核，从各自的映射恢复。两次恢复后，原SQLite连接都提交了休眠前开启的内存事务，随机值与各自休眠前一致。两个交换区都恢复为普通签名，`e2fsck -fn`通过。

还验证了外层文件系统在Ubuntu会话中保持挂载的情况。dm-linear持有原设备时，直接挂载返回`EBUSY`。在[同版内核](../../kernel/source.json)中，`drivers/md/dm.c`的设备持有者与`fs/super.c`中的超级块不同，`block/bdev.c`的`bd_may_claim`拒绝第二个持有者。为ext4单独建立设备映射，排除两份休眠文件所在的5段后，普通文件可在休眠前打开、恢复后继续写。卸载并只读重挂后，两段内容都在。通过文件系统读取两份休眠文件的首块均返回I/O错误。

实机仍直接从原分区挂载Ubuntu根目录。实验只验证了附加ext4卷，不能直接把这份映射表用于根目录。要让所有启动入口遵守同一套范围保护，还需同步处理根设备识别、升级与修复流程。

本次未运行Android内核，卷口令由实验主机提供。量产QTEE授权、UFS读写隔离和真实桌面设备恢复仍待验证。实机的四项菜单可用Cold，休眠实验版Visor的[单次选择逻辑](../boot/switch/uefi/visor-v1.5.7.patch)只接受两项菜单。

### 原厂授权与Android内核

[早期驱动检查](../boot/switch/docs/qtee.md)对A、B槽的vendor ramdisk副本应用了同一补丁。普通清单需补`qseecom_proxy`、`si_core_module`、`mem_object`和`smcinvoke_dlkm`，Recovery清单已有四项。A槽声明KeyMint V3，常规封装转换由vold通过Keystore2请求，尚未确认首次挂载前可用的厂商休眠授权接口。

[Android 17实验入口](../boot/switch/android/early/guarded-resume.patch)检查已建立的活动映射，用本轮设备号初始化节点，在`/metadata`检查和挂载前提交恢复请求。两份AOSP源码副本已应用补丁，G++和Clang++在普通进程中都验证了入口拒绝路径。没有构建完整Android系统或安装实验init。

[小米公开源码](../kernel/android/)为6.6.57。补入`hwid`后，七处调用者可编译，`mi_fp.o`部分链接成功。`hwid`和`qcom_ice`各九个导出符号版本与A槽模块匹配。`ufshcd_qti_hba_init_crypto_capabilities`存在版本差异，保留同槽原厂UFS模块。

[6.6.118通用内核实验](../kernel/android/gki.md)在提交`7752f67`对应的源码上使用A槽配置编译内核及96个模块。9314个公开符号、两槽各48个关键模块的导入和31个相关结构的直接布局均通过检查。A槽基础镜像扩大检查覆盖556个模块。原厂和实验构建的96个系统模块分别通过各自内核的模块证书验证。原厂UFS主机私有区的分配量与内建类型大小相差40字节，保护逻辑通过SCSI主机识别归属。

当时的[休眠保护](../boot/switch/docs/kernel.md)在两套源码上都通过启用和禁用配置的对象编译与部分链接。原厂驱动的Hibern8唤醒分支可能跳过密钥钩子，实验内核要求生成镜像前确认链路已关闭。在停止其他CPU后和恢复放行前，内核会检查隔离层是否还有排队的请求。恢复时还需独立验证[所有旧密钥引用](../boot/switch/docs/qtee.md#恢复后第一次读写会用到哪些密钥)、新授权和控制器。缺少厂商驱动时禁止休眠。五项存储配置、设备实际加载、真实授权和断电恢复仍待验证。

### 2026-12-29 · QTEE通信和存储配置

本机Ubuntu的[ICE检查](../boot/switch/tools/audit-hwkm.sh)确认了HWKM v2、64个硬件槽和当前队列的`raw_keys`模式。该版本驱动的日志表明固件报告支持四项封装密钥操作。Android已有卷使用`wrappedkey_v0`，仍需原厂KeyMint路径。未提交密钥请求。

[授权回调](../boot/switch/docs/qtee.md#恢复内核如何等待安全服务)由专用设备在恢复期间执行。内核要求UFS控制器对该设备存在有效依赖。驱动还须确认QTEE的共享内存、监听器、看门狗和本次启动的授权有效。原厂服务尚未接入，交替休眠保持关闭。

使用Clang和LLD 18.1.8在小米6.6.57和通用6.6.118上复测。两套源码分别通过保护开关两种构建的对象和符号检查。启用时还把设备电源管理、驱动绑定和平台总线对象加入部分链接，核对授权设备的依赖查询和恢复回调。

在通用内核6.6.118上用[带专用授权回调的保护补丁](../kernel/android/gki.md#专用授权回调的完整构建)完整链接了内核和96个模块。小米更新包`OS4.0.5.0.XPYCNXM`中556个模块的30267项导入均通过离线核对。两套公开源码在`olddefconfig`后都丢失了[五项原厂存储配置](../kernel/android/gki.md#五项原厂存储配置)。加入第三方SCSI和F2FS候选实现后能保留三项，完整链接仍有13条存储声明缺失、2条类型存在实质差异。第三方代码没有并入内核补丁。

[SukiSU报告包1.2](../boot/switch/docs/usage.md)增加了`/data`的F2FS挂载选项、存储属性和UFS直接依赖检查。在本机Ubuntu解出两个检查程序后，sh与BusyBox的输出相同。UFS对ICE有一条显示`active`的直接依赖。挂载检查未确认唯一的`/data` F2FS记录。strace未发现两个程序写入设备或文件。Android安装器仍按原流程将报告写到rescue，未在Android运行本次构建。

1.3将F2FS内核能力、卷特性和挂载选项分开报告。1.4增加本次启动的恢复参数名检查。[同版中国区固件](../boot/switch/docs/qtee.md#原厂第一阶段与系统服务)的第一阶段init里可以找到`androidboot.hibernation_resume_device`，静态bootconfig里未见该文本。Android运行时是否有这个参数仍需实机报告，参数名本身不能证明跨启动授权已完成。

### 2026-12-30 · 跨启动授权和UFS密钥槽

[保护补丁](../boot/switch/docs/kernel.md#恢复时如何检查密钥槽)在冷启动读写镜像卷头前、恢复内核启用UFS密钥槽前分别核对[可信端的启动绑定](../boot/switch/docs/qtee.md#跨启动授权如何核对)。恢复时逐槽检查授权和编程结果，恢复后每次取用硬件封装密钥也要核对本次授权。

两份补丁在小米`45fb9bd6`和Android通用内核`68323fb3`相关源码上均以`--fuzz=0`应用。用后者的ARM64 `gki_defconfig`运行`tests/test-pm-build.sh`，启用和关闭保护的对象编译都通过。启用时部分链接通过，ARM64调用位置检查覆盖取槽、后续重置和恢复回调。本轮未构建完整内核。原厂可信服务接口、实际封装更新及硬件槽恢复仍未验证，交替休眠保持关闭。

### 2026-12-30 · 为每次休眠单独核对授权

同一次开机里取消休眠后重试，源启动代号不变。实验内核给每次准备分配独立的[快照编号](../boot/switch/docs/kernel.md#如何区分同一次开机的多份快照)，冷启动和镜像恢复时分别与可信端登记的编号核对。完整读入镜像后才重置交换区签名。

在Android通用内核`68323fb3`的ARM64 `gki_defconfig`上，两种配置的对象编译、开启时部分链接和读写调用位置检查均通过。[关联条件测试](../boot/switch/tests/test-binding.c)在本机ARM64用户进程中运行，通过了空记录、缺失或相同启动代号、编号不符和完整匹配等检查。小米`45fb9bd6`只验证了补丁应用。没有对实机卷执行读写测试。现有[KeyMint V3接口](../boot/switch/docs/qtee.md#原厂可信应用与授权范围)未定义休眠授权，原厂可信端尚未接入。

### 2026-12-30 · KeyMint附加扩展

Android允许硬件服务直接附加Binder扩展，服务清单无法单独回答[默认KeyMint实例有没有附加对象](../boot/switch/docs/qtee.md#怎么确认厂商有没有给keymint附加扩展)。[PianoSwitch KeyMint 1.0](../boot/switch/docs/usage.md#检查默认keymint实例的附加扩展)在SukiSU Nova导入时查询该实例，分别显示声明状态和扩展查询结果。程序只读Binder元数据，未调用存储密钥转换。

ARM64 Ubuntu使用Clang、NDK r27d和VNDK 34的系统Binder接口构建检查包。验证了ZIP文件清单、缺少安装环境时退出、ARM64加载器及四个Binder导入。未在Android中运行。即使查询成功，也需要厂商的接口定义和实机授权证据才能判断能否在恢复内核中签发本次启动的封装。

## 2026-12-28 · 存储演练

Ubuntu根分区维持256GiB，缩容已暂停。192GiB方案仅在4KiB逻辑扇区的GPT副本上演练移动EFI与Ubuntu、归还64GiB给Android。文件系统练习使用单独的镜像。容量报告只反映采集时的状态，不能据此直接移动实机分区。[归档目录](../storage/)区分离线检查和会写入维护配置的安装工具。

## 查阅提交历史

PianoSwitch的22条原始提交通过`6f3a8c0`并入PianoCore。原项目最后一条提交是[30eec27](https://github.com/Qintsg/PianoCore/tree/30eec27a11679ce05a0c46a22ae53e742e8a2525)。并入前的文件路径从旧仓库根目录开始。以下命令分别列出原始历史、当前分支的集成记录和合并后的切换器改动。

```sh
git log --reverse --oneline 30eec27
git log --first-parent --oneline 8eb77f9..main
git log --oneline 6f3a8c0..main -- platform/boot/switch
```
