# 构建和使用

以下命令从`platform/boot/switch`目录执行。实际休眠存在数据丢失风险，请只在离线副本中研究启动流程。

## 构建与测试

在ARM64 Ubuntu安装GNU-EFI、GCC、binutils、make、patch、mtools、dosfstools、BusyBox、zip和jq。准备[Visor上游](https://github.com/IO-ZetZor/Visor-BootManager)源码，包含提交`71a05b5945e37903cfeeaf69c76220fdf5861ac9`。

```sh
bash scripts/build-visor.sh /path/to/Visor-BootManager
bash tests/test-esp.sh /path/to/esp.img
```

测试使用512MiB FAT镜像的内存副本。另一个测试`tests/test-request.sh`仅接受来自`/dev/shm/piano-switch.*/loop.img`的回环FAT挂载点，需要对该副本有写权限。它会临时替换副本内的加载器，再恢复原文件。镜像含设备信息，请勿上传。

## 检查默认KeyMint实例的附加扩展

在小米平板8 Pro的Android 17启动完成后，用SukiSU Nova导入`PianoSwitch-KeyMint-1.0.zip`一次。保留安装日志中以KeyMint开头的结果和声明状态。查看完可以移除模块，无需重启。检查只显示在安装日志里，不挂载分区，不创建开机任务，也不发起密钥操作。程序无法判断首次挂载前的可用性，见[结果解释](qtee.md#怎么确认厂商有没有给keymint附加扩展)。

构建时使用Linux主机上的Clang、LLD、LLVM工具、BusyBox、make、zip和unzip。`ANDROID_NDK_ROOT`指向解压后的[NDK r27d](https://dl.google.com/android/repository/android-ndk-r27d-linux.zip)目录。主机编译器使用其中的ARM64开发文件，无需运行包内的x86工具。服务管理器使用[Android系统接口](https://android.googlesource.com/platform/frameworks/native/+/ae266dcb706d083868578cfedce381ef44488a07/libs/binder/ndk/libbinder_ndk.map.txt#96)，还需准备Google发布的[VNDK 34](https://android.googlesource.com/platform/prebuilts/vndk/v34/+/c6a2527f4e03a89896f9d44331bc6fe91f679aab/arm64/)编译输入。

```bash
set -eo pipefail
export PIANO_BINDER_SDK=$(mktemp -d)
v=https://android.googlesource.com/platform/prebuilts/vndk/v34/+/c6a2527f4e03a89896f9d44331bc6fe91f679aab/arm64
mkdir "$PIANO_BINDER_SDK/android"
curl -fsSL "$v/include/frameworks/native/libs/binder/ndk/include_platform/android/binder_manager.h?format=TEXT" |
    base64 -d > "$PIANO_BINDER_SDK/android/binder_manager.h"
curl -fsSL "$v/arch-arm64-armv8-a/shared/llndk-stub/libbinder_ndk.so?format=TEXT" |
    base64 -d > "$PIANO_BINDER_SDK/libbinder_ndk.so"
make keymint-report
```

[打包脚本](../scripts/package-keymint.sh)在发布到本地`private/`前运行[离线检查](../tests/test-keymint-report.sh)。检查包内文件、安装环境限制、ARM64系统加载器和四个Binder导入。链接用的库不打进模块。查询时限沿用Android 17 [dumpsys的10秒默认值](https://android.googlesource.com/platform/frameworks/native/+/ae266dcb706d083868578cfedce381ef44488a07/cmds/dumpsys/dumpsys.cpp#139)。

## 检查条件

在ARM64 Ubuntu上用make、GCC、静态C库和zip运行`make report`，即可生成`private/PianoSwitch-Report-1.4.zip`。仅限rescue位于sda32且挂载到/mnt/rescue的piano平板。Android启动完成后在SukiSU Nova中从本地导入一次，报告写入`/mnt/rescue/Piano-Switch-Report.*`。无需执行按钮或立即重启。检查码2表示休眠条件未满足，采集完整性以报告末行“采集结束”为准。启动计时属性可能缺失，开机后可见的服务不能证明早期解锁成功。

报告会在本次启动的`/proc/bootconfig`中查找`androidboot.hibernation_resume_device`，仅报告看到了该名称、未见该名称或无法确认。可与[同版固件的静态检查](qtee.md#原厂第一阶段与系统服务)对照。看到名称仍需核实参数是否有效，无法据此判定QTEE已授权。

[挂载检查](../android/native/storage-report.c)分开报告三项信息。

| 报告项 | 读取位置 | 如何判断 |
| --- | --- | --- |
| F2FS内核特性 | `/sys/fs/f2fs/features/hybrid` | `supported`说明内核声明支持该特性 |
| `/data`的F2FS卷特性 | 以挂载目录的设备号定位对应的`/sys/fs/f2fs/<设备>/feature_list/hybrid` | `supported`和`unsupported`是该卷的特性报告值 |
| `/data`的F2FS挂载选项 | 模块所在命名空间的`/proc/self/mounts` | 只说明是否显示`hybrid`选项 |

只有一条完整的`/data`挂载记录且类型为F2FS时才检查卷和挂载选项。MIFS单独提示。节点缺失或访问受限时无法确认，其他卷的属性计数也不能代替本卷结果。这三项都无法证明本次写入实际使用了哪个存储区域。不要据此调整存储参数。

[UFS只读检查](../android/module/ufs-report.sh)分别统计SCM、QTEE共享内存桥、`smcinvoke`、`mem-object`和ICE的可见平台设备绑定数。能确认唯一的UFS电源配置时，再统计UFS直接依赖中显示`active`的数量，记录平台驱动归属、系统休眠和运行时休眠的电源目标。驱动名不同或权限受限时可能查不到绑定。计数不包含间接依赖，无法证明存在休眠授权设备或安全通道已恢复。`spm_target_link_state=HIBERN8`表示配置允许直接唤醒。即便显示`OFF`，也要在设备冻结后确认实际链路。报告不会改电源参数或请求可信授权。

- Android端在构建Visor后用`bash scripts/package.sh`生成`private/PianoSwitch.zip`。SukiSU Nova导入不会写EFI。包内的EFI文件仅用于比对。默认执行按钮只检查恢复条件。
- Ubuntu端用`sudo bash ubuntu/ubuntu-check.sh`检查启动项、交换区和logind状态。返回2表示仍有阻碍。检测到等待中的进程时需要复查是否持续阻塞。

两个系统分别需要可用的持久休眠介质和早期恢复路径。仅有zram或内核支持disk不足以保留会话。休眠后不得从另一个系统写入已休眠系统挂载的文件系统。调整分区、更新系统、切换内核之前，必须先正常恢复并结束所有待恢复会话。

### 在Android预留16GiB

`bash scripts/package.sh`会另外生成`private/PianoSwitch-Space-16GiB-v1.2.zip`。仅限已确认rescue挂载在/mnt/rescue的piano平板。**在SukiSU Nova导入就会尝试占用16GiB**。需确保/data有至少36GiB可用空间，全程保持供电。目标是独立目录中的`/data/piano-switch/hyperos.img`，程序检查旧目录以防重复分配，不修改原有加密策略，报告保存在`/mnt/rescue/Piano-Space.*`。若创建报告前停止，安装窗口会显示步骤和退出码。模块无开机任务，卸载后文件仍保留。重复导入只检查现有文件。

程序先在私有目录创建匿名临时文件，固定后分配空间，检查移动次数、范围和可用空间。只有通过检查才发布文件。权限、文件级加密、压缩、空洞或不支持的范围标记都可能使操作停止。目录同步失败时可能已发布文件，应检查报告和路径。现阶段只预留空间，未格式化或激活，禁止按物理地址写入。若需释放空间，须确认文件仍为未使用的预留文件，且没有挂接设备、活动交换区和待恢复镜像。

### Ubuntu分区内预留空间

`ubuntu/reserve.sh`在小米平板8 Pro的Ubuntu根分区创建`/var/lib/piano/hibernate/ubuntu.img`和`hyperos.img`，各预分配16GiB，目录权限0700，文件权限0600。已有目录会阻止重复执行。脚本只预留空间，不设置开机任务。需要释放空间时，应先确认两个文件仍是未使用的预留文件，没有绑定回环设备、交换区或待恢复会话。

ext4可能将预分配范围标为unwritten。绕过文件系统写入不能让ext4得知写入已完成。即使写满文件，物理位置也不能当成永久地址。跨系统直接映射这些区段可能破坏文件系统。Ubuntu原生交换文件可用恢复偏移定位，但当前实验要求独立加密映射，不能把普通交换文件直接用于本项目。

## 交替休眠实验

`runtime/switch.sh`默认仅检查。实验路径要求两端各有独立的LUKS映射卷、稳定的早期解锁和恢复参数、足够的剩余交换空间及配套Visor。Android需要在[first stage init](https://android.googlesource.com/platform/system/core/+/545d2487e38192a2ce25040897ced877cf6b4f53/init/first_stage_init.cpp)尝试恢复之前建立映射。[Android检查脚本](../android/module/android-check.sh)还要求专用内核入口、零偏移和本次启动记录。它仅检查可见条件，不能申请授权。普通模块启动时已经错过首次挂载前的时机。当前包不包含早期解锁程序，也不会创建恢复卷。

只有两端分别通过实际休眠、恢复、解锁和外设测试后，才可由维护者在受保护的安装目录登记本机验证记录。模块不提供该记录。实验路径会登记一次性目标、卸载EFI、请求内核写盘后重启，并在恢复或休眠调用失败返回时尝试清理。该路径直接调用内核，缺少桌面休眠钩子及Android锁屏联动，异常断电后也可能残留请求。不得用于日常设备。详见[内核休眠注意事项](https://docs.kernel.org/power/swsusp.html)。

## 单次引导协议

实验补丁只接受两个入口，标识为`ubuntu`和`hyperos`。为防止不匹配的引导器接收请求，脚本要求目标加载器与本次构建相同。当前构建尚未在真机上验证，请勿直接替换实机EFI。下面的命令用于已经挂载的测试副本。

```sh
sh runtime/esp-request.sh arm ubuntu /path/to/test-esp
sh runtime/esp-request.sh cancel ubuntu /path/to/test-esp
```

请求文件`EFI/visor/next-os.once`只含目标标识和一个LF。请求工具拒绝覆盖已有请求。Visor在确认删除后才采用该目标，标准EFI一次性请求优先。写入后必须卸载EFI卷。切换失败时应在下一次启动前撤销请求。未经修改的Visor不消费该文件。
