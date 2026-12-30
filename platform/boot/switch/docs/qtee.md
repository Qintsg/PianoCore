# 早期解锁与原厂授权

以下命令从`platform/boot/switch`目录执行。只读取可信镜像的离线副本。

## 两套恢复卷与早期启动

两套系统各自需要一块启动时能独立访问的加密块设备。Ubuntu使用`/dev/mapper/piano-ubuntu`。HyperOS需要在首次挂载前创建名为`piano-hyperos`的映射，再由init发布块设备节点。识别程序扫描`/dev/block/dm-*`，根据设备号读取sysfs中的映射名称，找不到唯一匹配时停止。每个卷使用独立密钥、LUKS2 UUID、交换区UUID和系统标签。禁止通过另一套系统挂载休眠中的ext4或F2FS，也不能把普通文件的物理区段交给另一系统直接写入。两边即使都看得见同一个文件，也无法保证分配位置、缓存和恢复状态一致。

Ubuntu使用dracut和systemd。早期解锁必须先创建目标映射，内核参数中的`resume=/dev/mapper/piano-ubuntu`指向该映射。切换前同时检查活动交换区、映射和内核实际恢复设备。Android使用单独的早期启动路径。

Android 16和17的两份补丁都要求可信的早期环境在调用前完成UFS设备发现、密钥获取和映射创建，并提供`/piano/resolve`、`/piano/luks.uuid`和`/piano/swap.uuid`。两个标识文件各含36个字符的UUID，不能带换行。启用`ForceNormalBoot`时，`/piano`须位于切换根目录后的ramdisk内。不得同时配置原生静态恢复设备参数。标识检查无法验证镜像完整性，实际使用还需要防篡改和防重放机制。项目尚未提供设备端解锁、密钥托管和镜像认证。缺少这些条件时启用补丁可能导致无法开机。两份补丁仅供离线研究，尚未在原厂Android编译或启动。ZIP不含早期启动补丁。

### Android 17的受保护入口

[guarded-resume.patch](../android/early/guarded-resume.patch)针对[Android 17的init](https://android.googlesource.com/platform/system/core/+/545d2487e38192a2ce25040897ced877cf6b4f53/init/first_stage_init.cpp)，与下面的Android 16只读补丁分开使用。它要求配套的[内核保护](kernel.md)、可信的ramdisk和已经认证重建的`piano-hyperos`映射。还需将`src/piano_probe.h`、`src/piano_resume.h`和`src/piano_device.h`放入同一份`init/`源码目录。恢复入口本身不建立映射，也不签发授权。

普通启动加载模块后，若检测到专用内核入口或实验配置，必须两者同时存在。Android的`androidboot.hibernation_resume_device`非空、启用早期调试控制台、充电模式或Recovery模式时会终止这条实验路径。受保护内核跳过`resume=`的自动设备查找，实际目标由PID 1提交。内核和配置均未启用时，保留AOSP默认流程。切换根目录后，重新检查配置和专用内核入口。

[Android 17的设备初始化](https://android.googlesource.com/platform/system/core/+/545d2487e38192a2ce25040897ced877cf6b4f53/init/first_stage_mount_android.cpp#93)会在`DoCreateDevices`内挂载`/metadata`，再处理逻辑分区。A、B两槽的fstab都将这个F2FS卷标为`first_stage_mount`。因此检查必须在基类创建设备之后、派生类调用`MountPartition`之前完成。不能等到`DoFirstStageMount`才发起恢复。

补丁通过[libdm](https://android.googlesource.com/platform/system/fs/fs_mgr/+/157112fcbaa00b6e84c63146cfde249c56cd652c/libdm/dm.cpp#495)确认`piano-hyperos`映射处于活动状态，再按本次启动的设备号调用[InitDmDevice](https://android.googlesource.com/platform/system/core/+/545d2487e38192a2ce25040897ced877cf6b4f53/init/block_dev_initializer.cpp#218)发布节点。随后检查四个驱动和唯一映射，向`/sys/power/piano_resume`提交一次路径。内核确认空卷后，init才检查交换区签名。受保护路径不会向通用`/sys/power/resume`写入请求。

首次挂载前缺少配置、硬件授权或映射时，实验init会终止，可能导致设备反复重启。其他内核、旧槽位、独立Recovery与外部引导入口也必须执行相同的镜像保护策略。尚未满足这些条件。请只做[离线检查](tests.md)。

### Android 16的只读检查

`android/early/first-stage.patch`基于AOSP android16-release的system/core。含/piano的实验构建仅在普通启动时进行只读检查。要求内核未提供disk且恢复设备为0:0。首次挂载前由`src/piano_probe.h`调用`resolve`检查映射身份和libblkid签名，仅接受普通交换区。遇到S1SUSPEND或未知签名会终止本次init流程，可能触发设备重启。实验路径不写/sys/power/resume，不生成/dev/.piano-resume。缺少/piano时沿用AOSP行为。此保护只覆盖实验分支，不能隔离其他引导入口或恢复后内核的读写。

### 固件交接与Android解锁

开发机的[固件和菜单](../../README.md)分别报告Project Silicium和Visor。以piano-uefi公开源码为参照，[选择器](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/selector/boot.c#L74-L98)记录ABL预载的Android内核和设备树等信息。[AndroidBoot](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/uefi/pianoPkg/Application/AndroidBoot/AndroidBoot.c#L187-L226)检查交接记录，调用[固件接口](https://github.com/xiaomi-pad-8-pro-development/android_device_xiaomi_piano-uefi/blob/c8ebf96d40573a3dc732aa79621ea673933bfeba/uefi/pianoPkg/Application/AndroidBoot/AndroidBoot.c#L31-L50)释放TrustZone监听器，成功退出UEFI启动服务后才进入Android内核。

释放监听器能让Android重新登记自己的服务。这个步骤无法为休眠镜像或存储密钥签发新授权。Visor只处理启动选择，密钥不经过ESP、EFI变量、设备树或内核命令行。

`src/unlock.c`是早期解锁程序的Linux实验实现。受信任的父进程通过匿名管道传入64字节高熵口令并关闭写端。程序检查LUKS2 UUID，只允许块设备，使用libcryptsetup创建系统专属映射。输入缓冲区锁定在内存中，用完清零。随后由`src/piano_probe.h`和`resolve`检查映射与交换区。这一步仍需要在Android移植依赖并接入可信密钥服务。当前测试使用临时随机口令，不验证跨启动密钥持久性。

原厂A槽的两个早期ramdisk中能找到QSEE和SMC相关内核模块，但未找到独立的KeyMint服务或cryptsetup程序。仅凭QTEE设备节点无法确认提前解锁可用。实际接入需在挂载用户数据之前建立可信密钥访问，验证受信任启动状态和防重放策略，再向解锁程序提供本系统密钥。不要在已休眠系统的数据卷上尝试解锁实验。

### 首次挂载前的密钥来源

在ARM64主机上用普通用户执行`bash tools/audit-keymint.sh vendor_a.img vendor_ramdisk00`。输入为可信的原厂EROFS镜像和LZ4格式的vendor ramdisk。需要支持`--cat`的dump.erofs、binutils、lz4和cpio。脚本只读取启动配置、动态依赖和UFS模块的调用关系。

本机A槽的vendor.keymint-qti和vendor.qseecomd由`on init`启动，程序和依赖在/vendor。KeyMint依赖Binder和libqtikeymint，qseecomd依赖libQSEEComAPI和libminkdescriptor。[AOSP的恢复检查](https://android.googlesource.com/platform/system/core/+/545d2487e38192a2ce25040897ced877cf6b4f53/init/first_stage_init.cpp)早于首次挂载。提前加载四个驱动仍缺少此时能调用的可信服务。`vendor.car.hiber=hiberExit`触发的服务重启发生在用户空间，不能保证恢复内核首次访问存储时密钥已可用。

恢复要处理两组密钥。

1. 休眠卷使用独立随机密钥。需要厂商支持的QTEE可信应用和ramdisk客户端，在无需挂载/vendor、/metadata和/data的条件下核验启动身份、卷标识、映射、镜像摘要及单次恢复计数，再解封装并经私有管道交给unlock。尚未确认本机提供此接口。
2. /data的元数据加密和文件加密使用[硬件封装密钥](https://source.android.com/docs/security/features/encryption/hw-wrapped-keys)。[KeyMint](https://android.googlesource.com/platform/hardware/interfaces/+/0162af698935100a590b7359581ac8b1b80693e5/security/keymint/aidl/android/hardware/security/keymint/IKeyMintDevice.aidl)的`convertStorageKeyToEphemeral`用于生成本次启动有效的存储密钥封装。UFS模块中可见`ufshcd_crypto_enable`调用`blk_crypto_reprogram_all_keys`。还需验证恢复内核如何在首次读写前取得本次有效的封装。若休眠文件本身也经过元数据加密，读取镜像前就需要重建该层。

### 原厂第一阶段与系统服务

在`platform/boot/switch`以普通用户检查同一版本的三份输入。需要Python 3.11以上版本、file和GNU grep。先解出`init_boot`中的第一阶段init文件、`vendor_boot`中的文本bootconfig和完整的system镜像目录。`system-root`下应有`system/bin/init`、`system/bin/vold`、`system/etc/init/hw/init.rc`和`system/lib64/libfs_mgr.so`。

```sh
uv run tools/audit-services.py system-root --early-boot init_boot/init vendor_boot/bootconfig
```

工具搜索普通文件中可见的固定文本，跳过软链接，不运行镜像中的程序。它只列出标记是否出现和匹配的相对路径。静态bootconfig按原样查找参数名，其余文件忽略大小写。未展开的压缩内容、运行时拼接的名称和安全固件内部行为不在检查范围内。

用[同批小米中国版更新包](#trustzone的休眠恢复通知)的`init_boot`、`vendor_boot`及`system`检查得到以下结果。

| 位置 | 可以确认的事实 |
| --- | --- |
| 第一阶段`init` | 包含`androidboot.hibernation_resume_device`和`/sys/power/resume`。未找到KeyMint、QSEE、QTEE或`vendor.car.hiber`文本 |
| `vendor_boot`的静态bootconfig | 未见该恢复参数名。引导器仍可能在启动时追加参数，可用[报告包](usage.md#检查条件)检查运行时文本 |
| `system/etc/init/hw/init.rc` | 第745至750行在`early-fs`启动vold，第940行开始的`post-fs-data`阶段在第999行调用`vdc keymaster earlyBootEnded` |
| `system`分区 | 4105个普通文件中有85个rc文件，未定位到`vendor.car.hiber`或`hiberExit`文本。vold、update_engine、libfs_mgr.so和libfs_mgr_binder.so四个文件中都能找到`/metadata/hybrid_enable`和`/sys/fs/f2fs/features/hybrid`这两段文本 |

系统分区里唯一包含`qteeconnector`的普通文件是`system/etc/vintf/compatibility_matrix.device.xml`。用XMLStarlet查看其中的`vendor.qti.hardware.qteeconnector`，HIDL 1.0和AIDL都列出`IAppConnector/default`与`IGPAppConnector/default`。[框架兼容性矩阵](https://source.android.com/docs/core/architecture/vintf/comp-matrices)描述框架对设备的要求。要判断具体实现，还要检查[设备清单](https://source.android.com/docs/core/architecture/vintf/objects)和服务实际启动时机。仅凭接口名无法确认首次挂载前能获得休眠授权。

[Android 17的第一阶段init](https://android.googlesource.com/platform/system/core/+/545d2487e38192a2ce25040897ced877cf6b4f53/init/first_stage_init.cpp#312)从`/proc/bootconfig`取得非空恢复设备后，会尝试把它写入`/sys/power/resume`。这个函数遇到打开或写入失败时记录错误并返回。[调用点](https://android.googlesource.com/platform/system/core/+/545d2487e38192a2ce25040897ced877cf6b4f53/init/first_stage_init.cpp#472)位于加载内核模块之后、普通挂载流程之前。原厂二进制中有这些文本，尚未验证它的完整控制流程。恢复时需要在首次挂载前单独确认授权成功，不能依靠稍后启动的vold或服务重启事件。

### 注册授权驱动与加载通信模块的先后顺序

A、B槽原厂启动配置均未启用`CONFIG_TEE`。两槽的[模块依赖检查](../../../kernel/android/check-stock.py)都确认了三条调用关系。`smcinvoke_dlkm`依赖`qseecom_proxy`提供的注册函数，`ufshcd_crypto_qti`依赖`qcom_ice`提供的硬件槽编程函数，`qcom_ice`又依赖`qcom_scm`。这些关系说明本机有厂商通信和存储驱动。模块导入表无法证明可信端接受某次授权。

[通用内核](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/init/main.c#1589)在执行ramdisk的init之前释放初始化代码。[Android 17的init](https://android.googlesource.com/platform/system/core/+/545d2487e38192a2ce25040897ced877cf6b4f53/init/first_stage_init.cpp#455)随后才加载vendor ramdisk中的模块。实验内核的`piano_sleep_register`位于`.init.text`，初始化完成后回调表只读。即使把四个通信模块加到普通启动清单，也赶不上注册窗口。

厂商授权驱动需要内建，在初始化期完成注册。实际认证时，再独立确认通信通道、监听器和可信服务均已就绪。恢复内核还要在用户进程被冻结时完成授权，不能等待用户空间的监听器。当前构建没有可登记的量产授权驱动。

[元数据密钥读取](https://android.googlesource.com/platform/system/vold/+/6d20a0078c2bcaa2499dc5d032f337bfe1182d9e/MetadataCrypt.cpp#121)需要访问fstab指定的目录，本机位于`/metadata`。[用户密钥目录](https://android.googlesource.com/platform/system/vold/+/6d20a0078c2bcaa2499dc5d032f337bfe1182d9e/FsCrypt.cpp#89)位于`/data`。[earlyBootEnded](https://android.googlesource.com/platform/system/core/+/545d2487e38192a2ce25040897ced877cf6b4f53/rootdir/init.rc#711)在挂载`/data`后触发。仅提前启动KeyMint仍然缺少首次挂载前可用的授权输入。

### 原厂KeyMint与UFS恢复检查

用普通用户运行以下命令。三个输入依次为已解出的vendor根目录、vendor ramdisk的模块目录和vendor_dlkm根目录。仅使用同一系统版本、同一槽位的可信镜像。

```sh
uv run tools/audit-ice.py vendorfs lib/modules dlkm > report.json
```

工具用pyelftools分析ELF依赖和模块导入符号，并读取VINTF和安全存储配置。external表示从vendor/lib64及当前入口无法补齐的依赖。报告不模拟Android链接器命名空间，也不覆盖全部动态加载的库。它不会执行镜像中的二进制程序，不能用作启动授权。

本机A槽提供KeyMint V3。libqtikeymint导出convertStorageKeyToEphemeral和earlyBootEnded。KeyMint、qseecomd以及RPMB和文件监听器这四个入口合计涉及30个vendor文件，另需系统链接器、Binder NDK等。原厂gpfspath_oem_config.xml指定/data/vendor/tzstorage/和/mnt/vendor/persist/data/。配置只能说明可访问路径，不能判定某次授权一定访问它们。

首次挂载前应由厂商支持的受信任客户端在ramdisk内完成授权。需在文件系统均未挂载时证明QTEE和RPMB监听器可用、密钥操作不依赖上述文件路径，并由可信端拒绝旧镜像。若HyperOS休眠文件仍经过dm-default-key，还需先取得该层的本次启动封装。不能挂载休眠中的/metadata来读取密钥目录。原厂常规[元数据解锁流程](https://source.android.com/docs/security/features/encryption/metadata)依赖vold和KeyMint。目前未确认独立授权入口。

原厂内核启用UFS BSG和内联加密。449个ramdisk模块与403个vendor_dlkm模块中，仅ufs_qcom.ko直接引用android_rvh_ufs_reprogram_all_keys跟踪点。不能据此排除内核内置回调或固件内部处理。[Android 15的6.6通用UFS驱动](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/drivers/ufs/core/ufshcd-crypto.c)在钩子未接管时调用[通用密钥槽恢复函数](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/block/blk-crypto-profile.c)。后者复用已有密钥对象，编程失败时发出警告，函数没有返回错误码。本机二进制确认存在调用，未验证运行时分支。

### 恢复后第一次读写会用到哪些密钥

A、B槽的vendor ramdisk都为`/data`列出F2FS和MIFS。两项都在`fileencryption`和`metadata_encryption`中指定了`wrappedkey_v0`。[Android的硬件封装说明](https://source.android.com/docs/security/features/encryption/hw-wrapped-keys)要求每次启动生成新的临时封装密钥。以下调用关系来自本次构建的Android 6.6.118公开源码，MIFS的内部行为还需小米源码或实机证据。

| 持有引用的位置 | 需要单独检查的原因 |
| --- | --- |
| [dm-default-key](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/drivers/md/dm-default-key.c#278) | 元数据请求使用映射对象中的密钥。带文件加密标记的请求会跳过这一步。 |
| [fscrypt主密钥](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/fs/crypto/keyring.c#469) | 同一用户再次添加已存在的密钥时，内核可以直接返回成功，原对象仍然保留。 |
| [文件与加密模式](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/fs/crypto/keysetup.c#191) | 模式密钥准备好后，新打开的文件也可以复用该对象。没有驻留在硬件槽里的密钥可能在后续读写中再次使用。 |
| [块设备请求](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/include/linux/blk-crypto.h#90) | 多个请求可以引用同一个不可变密钥对象。旧请求全部完成并从设备移除密钥前，不能释放对象或原地覆盖封装。 |
| [UFS硬件槽](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/block/blk-crypto-profile.c#420) | 通用重编程函数只遍历当前槽位。它无法验证前四处引用是否属于本次启动。 |

因此，重新添加文件密钥成功、KeyMint服务重启、UFS回调执行都不足以允许首次读写。可信驱动须确认本次授权涵盖元数据和所有活动文件密钥，并证明旧封装无法到达控制器的写槽接口。内核在[暂停和恢复期间](kernel.md#隔离层与等待)检查隔离层队列。这个检查无法覆盖尚未提交给该层的请求。缺少任何一项证据时保持休眠关闭。

### 怎么确认厂商有没有给KeyMint附加扩展

[小米的密钥管理说明](https://trust.mi.com/docs/miui-security-white-paper-global/3/2)介绍了通用密钥管理和认证能力，未说明piano的休眠授权接口。[Android的AIDL HAL规范](https://source.android.com/docs/core/architecture/aidl/aidl-hals#attached-extension-interfaces)允许厂商把扩展直接挂到已有Binder对象上。这类扩展可以不单独注册服务。仅凭VINTF和服务名清单无法确认默认KeyMint实例有没有附加扩展。

[检查包](usage.md#检查默认keymint实例的附加扩展)只查询`android.hardware.security.keymint.IKeyMintDevice/default`。程序通过[服务管理器](https://android.googlesource.com/platform/frameworks/native/+/ae266dcb706d083868578cfedce381ef44488a07/libs/binder/ndk/service_manager.cpp#88)检查声明和当前可见性，再用[`AIBinder_getExtension`](https://android.googlesource.com/platform/frameworks/native/+/ae266dcb706d083868578cfedce381ef44488a07/libs/binder/ndk/ibinder.cpp#1057)读取是否附加对象，随即释放取得的引用。程序不调用KeyMint业务方法或扩展方法。

| 启动后观察到的结果 | 能确认的范围 |
| --- | --- |
| 存在附加扩展 | 默认实例附加了对象。需要小米或高通提供对应接口定义、适用固件和授权条件才能判断用途 |
| 默认实例未附加扩展 | 本次查询成功且返回空对象。独立注册的服务和可信固件内部能力仍未知 |
| 服务不可见、查询失败或超时 | 没有足够信息判断。声明可见性和当前服务可见性分别记录 |

### 跨启动重新授权与UFS钩子的边界

用普通用户检查同一槽位的原厂文件。策略来自odm的/etc/selinux，驱动来自vendor ramdisk。需要SETools、uv和Python 3.11以上版本。

```sh
bash tools/audit-storage-policy.sh odm/etc/selinux/precompiled_sepolicy
uv run tools/audit-ufs-hook.py lib/modules/ufs_qcom.ko
```

本机A槽预编译策略中，只有vold对vold_key有convert_storage_key_to_ephemeral权限。keystore能查找KeyMint服务。init没有查到对应授权。离线策略不能证明首次挂载时策略已加载，也不覆盖运行时修改。

[AOSP vold](https://android.googlesource.com/platform/system/vold/+/6d20a0078c2bcaa2499dc5d032f337bfe1182d9e/Keystore.cpp#153)把长期封装交给[Keystore2](https://android.googlesource.com/platform/system/security/+/cbb2ef1617a94d6cdf2dc2ccb7a545575dbb20cb/keystore2/src/security_level.rs#1104)检查权限，再调用KeyMint。旧的每次启动封装不满足输入条件。原厂服务导出方法不代表可信应用接受休眠恢复请求。尚未确认无挂载时的长期封装来源、用户凭据授权和防重放机制。恢复用户凭据加密数据仍须满足[用户解锁条件](https://android.googlesource.com/platform/system/vold/+/6d20a0078c2bcaa2499dc5d032f337bfe1182d9e/FsCrypt.cpp)。

[工具](../tools/audit-ufs-hook.py)使用pyelftools和Capstone核对A、B槽的主机模板、两份电源管理回调表、链路恢复分支和密钥钩子的返回值。只接受已确认的编译形式。`ufshcd_wl_resume`中的Hibern8成功分支会跳过控制器重置。`ufs_qcom_resume`引用`qcom_ice_resume`，单凭此调用无法证明跨启动授权或控制器重置发生过。

| 回调写入的err | 本机ufshcd_crypto_enable的行为 |
| --- | --- |
| -EOPNOTSUPP（-95） | 调用blk_crypto_reprogram_all_keys |
| 0 | 跳过通用调用 |
| 其他错误 | 同样跳过通用调用，错误没有向上传递 |

ufshcd_hba_enable在探测、初始化和控制器复位时均可能执行。钩子只能用于已获授权后的槽位重编程，不能据此判断本次属于休眠恢复。不得在回调内等待依赖同一UFS设备的用户空间服务。

恢复必须在存储请求仍被阻止时完成授权与密钥对象更新。[dm-default-key](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/drivers/md/dm-default-key.c)和[fscrypt](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/fs/crypto/inline_crypt.c)各自持有密钥对象。只更新已占用的槽位会遗漏后续分配使用的对象。控制器恢复路径还必须独立检查更新结果，失败时不得放行读写。[保护补丁](kernel.md)在生成快照前要求确认链路已关闭，恢复后要求独立核实主机状态。当前缺少厂商授权驱动和实机证据，保持自动恢复关闭。

### 普通启动时哪里可能写入磁盘

Android 17的参考实现中，取得长期封装与生成本次启动的临时封装分属两个步骤。它们对存储的依赖不同。

1. [元数据加密](https://android.googlesource.com/platform/system/vold/+/6d20a0078c2bcaa2499dc5d032f337bfe1182d9e/MetadataCrypt.cpp#145)要先取得已有密钥。使用Keystore保护外层时，[BeginKeystoreOp](https://android.googlesource.com/platform/system/vold/+/6d20a0078c2bcaa2499dc5d032f337bfe1182d9e/KeyStorage.cpp#298)可能清理旧文件、写入已升级的封装并立即或延后提交。不能在休眠卷暂停期间把这条路径当作只读操作。
2. [KeyUtil](https://android.googlesource.com/platform/system/vold/+/6d20a0078c2bcaa2499dc5d032f337bfe1182d9e/KeyUtil.cpp#142)选择`wrappedkey_v0`时使用Keystore。[Keystore2](https://android.googlesource.com/platform/system/security/+/cbb2ef1617a94d6cdf2dc2ccb7a545575dbb20cb/keystore2/src/security_level.rs#1104)检查描述符和调用权限，随后调用KeyMint。收到`KEY_REQUIRES_UPGRADE`时，它请求升级后重新转换。[vold的exportKey](https://android.googlesource.com/platform/system/vold/+/6d20a0078c2bcaa2499dc5d032f337bfe1182d9e/Keystore.cpp#169)使用临时封装，忽略该转换返回的`upgradedBlob`。

以上路径来自AOSP，无法证明原厂QTEE内部不依赖磁盘。实际重新授权仍需要量产服务在原访问策略下独立完成认证和封装更新，保证首次挂载前和进程冻结期间都不依赖被暂停的卷。恢复内核还要验证同一份快照和有效的存储对象，再进入[逐槽恢复](kernel.md#恢复时如何检查密钥槽)。

### 跨启动授权如何核对

[实验内核](kernel.md#恢复时如何检查密钥槽)要求厂商可信服务在两次启动之间保存同一笔经过认证、只能使用一次的恢复记录。以下是驱动必须满足的条件。尚未找到本机原厂服务提供这些操作的公开调用规范。

- 内核每次准备休眠都用`uuid_gen`生成新的快照编号，取消后重试也会更换。`prepare`把编号交给可信端并取回非零源启动代号。`validate`、`seal`和`cancel`都指定该编号，可信端须把它与启动身份、卷、完整镜像和单次使用条件绑定。系统已经恢复过一次时，这个代号必须与上次恢复核准的当前启动一致。
- 冷启动时，`authenticate`在`swsusp_check`读写卷头前核实镜像和卷。待恢复镜像必须有两个非零且不同的启动代号和非空快照编号。可信端须从已认证的记录中返回编号。冷启动内核随后与[镜像头](kernel.md#如何区分同一次开机的多份快照)核对。空卷不得附带任何绑定。
- 恢复内核在`authorize_ufs`里向可信端重新确认同一笔记录。源启动代号和快照编号都须与休眠内核保存的值一致。`refresh`应在核实硬件后按本次启动和快照编号消费记录。可信端负责验证当前启动身份、用户访问策略、镜像完整性和防重放。两个内核的普通内存不能互相传递认证结果，代号本身不授予访问权。
- 厂商驱动须为存活的密钥对象取得本次启动有效的封装，维护对象生命周期和撤销状态，并登记后续新建对象。`resolve_key`在块层锁内只查询本地记录，需核对对象、启动代号、控制器和访问策略。不能只按内存地址放行，也不能等待QTEE、用户进程或磁盘。授权记录在写槽和使用期间必须保持有效。消费恢复票据后仍要保留本次启动的有效记录。

块层用原对象查找缓存和逐出槽位。写槽时只使用`resolve_key`返回的不可变对象，检查封装类型、加密模式、数据单元和编号长度。恢复驻留槽时直接返回原对象会被拒绝。恢复后才首次使用的旧对象也须由可信驱动映射到当前封装。只有本次启动新建并登记的对象才能直接用于后续请求。每个绑定必须保持稳定，直到相关请求结束、槽位逐出、上层释放对象。驱动须通过`blk_crypto_init_key`创建有效对象，禁止按地址复用已撤销的绑定。

尚无原厂驱动负责这些对象的签发、登记、撤销及释放。补丁没有迁移`dm-default-key`或`fscrypt`持有的引用，也没有原地改写封装。只允许按槽号逐出的驱动，参见[小米的逐出回调](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/ufs/host/ufshcd-crypto-qti.c#L91-L111)。

### 本机能否把长期封装转换成本次启动的封装

在本机Ubuntu上从仓库根目录运行`bash platform/boot/switch/tools/audit-hwkm.sh`。工具要求有读取本次内核日志的权限，只查询设备关系、队列能力和启动日志。它按[发行记录](../../../../kernel/abi.json)选择已核对的驱动版本。缺少设备关联、日志不完整或当前队列模式与记录不一致时停止。

2026-12-29，本机`7.4.0-rc2-piano113`的UFS控制器关联到同一个ICE设备的两条启动记录。硬件密钥管理器为HWKM v2，`sda`有64个硬件槽，队列当前只支持`raw_keys`。这描述的是Ubuntu队列接受的密钥类型，与Android磁盘上的加密状态无关。

[ICE驱动](https://github.com/yzddmr6/linux-sm8750/blob/e87020348141086978e542fcd9661fbf4359e82a/drivers/soc/qcom/ice.c#L179-L190)只有在[SCM能力查询](https://github.com/yzddmr6/linux-sm8750/blob/e87020348141086978e542fcd9661fbf4359e82a/drivers/firmware/qcom/qcom_scm.c#L1496-L1507)全部成功后，才会输出本机看到的`Not using HWKM`。这四项是派生软件密钥材料、生成、准备和导入封装密钥。其中[准备操作](https://github.com/yzddmr6/linux-sm8750/blob/e87020348141086978e542fcd9661fbf4359e82a/drivers/firmware/qcom/qcom_scm.c#L1605-L1617)需要有效的长期封装，返回只在本次启动有效的临时封装。日志能证明固件报告有这些接口。本次没有向可信端提交任何密钥请求。

本机Android的文件和元数据加密都使用`wrappedkey_v0`。[Android存储加密规范](https://source.android.com/docs/security/features/encryption/hw-wrapped-keys)区分了这条经KeyMint处理的旧路径和Android 17支持的主线`wrappedkey`路径。两者的存储格式不兼容。现有卷须继续使用原厂格式。改启动参数或切换Ubuntu的ICE模式无法给已有数据重新授权。

还需由原厂确认两项条件。冷启动时，可信服务能否在挂载前认证镜像并保留单次恢复记录。恢复内核接管后，同一服务能否在用户进程冻结时验证记录、按原有身份策略重新授权文件和元数据密钥，并在完成后消费记录。只有同时满足这两项，下面的内核入口才能用于实际恢复。

### QTEE请求在等谁

小米公开的[平台配置](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/arch/arm64/configs/vendor/sun_perf.config#L228-L230)把SI Core和内存对象驱动编为模块。[SI Core](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/firmware/qcom/si_core/qcom_scm_invoke.c#L12-L46)收到`-EBUSY`时每轮休眠30毫秒，最多尝试200次。这只限制忙状态的重试次数。每次[底层调用](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/firmware/qcom_scm.c#L2325-L2385)本身还可能等待中断，不能把6秒当作整个请求的时限。

[SI Core处理返回值](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/firmware/qcom/si_core/si_core.c#L999-L1017)时区分对象回调和旧式监听器。以下两条路径用piano-LAB的[公开模块源码](https://github.com/piano-LAB/android_kernel_xiaomi_sm8750-modules/blob/c342162f7a54c14e13b9872962d341f47004bf75/qcom/opensource/securemsm-kernel/Kbuild#L41-L48)核对，范围限于选择`si_core_xts`的构建。量产模块的具体实现尚待确认。

- [对象回调](https://github.com/piano-LAB/android_kernel_xiaomi_sm8750-modules/blob/c342162f7a54c14e13b9872962d341f47004bf75/qcom/opensource/securemsm-kernel/smcinvoke/si_core_xts/smci.c#L1010-L1066)需要返回结果时，调用线程会等待[用户进程提交响应](https://github.com/piano-LAB/android_kernel_xiaomi_sm8750-modules/blob/c342162f7a54c14e13b9872962d341f47004bf75/qcom/opensource/securemsm-kernel/smcinvoke/si_core_xts/smci.c#L1177-L1210)。`TASK_FREEZABLE`允许线程参与冻结，无法让已冻结的进程应答。
- [旧式监听器入口](https://github.com/piano-LAB/android_kernel_xiaomi_sm8750-modules/blob/c342162f7a54c14e13b9872962d341f47004bf75/qcom/opensource/securemsm-kernel/smcinvoke/si_core_xts/qseecom.c#L221-L239)虽然向代理登记了回调，这份实现直接返回`-EOPNOTSUPP`。

诊断包分别统计[`smcinvoke`](https://github.com/piano-LAB/android_kernel_xiaomi_sm8750-modules/blob/c342162f7a54c14e13b9872962d341f47004bf75/qcom/opensource/securemsm-kernel/smcinvoke/si_core_xts/smci.c#L1778-L1790)和[`mem-object`](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/firmware/qcom/si_core/xts/mem-object.c#L528-L541)的平台设备绑定。驱动绑定成功仍须由厂商证明授权请求能在用户进程冻结期间独立完成，不能用等待监听器的调用测试这条路径。

### 恢复内核如何等待安全服务

小米公开的[存储控制器驱动](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/ufs/host/ufshcd-crypto-qti.c#L70-L87)在`reset_in_progress`置位时拒绝密钥编程。[主机重置函数](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/ufs/host/ufs-qcom.c#L950-L1037)在退出前清除此标志，[调用方](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/ufs/host/ufs-qcom.c#L5248-L5256)遇到错误也可能告警后返回成功。[UFS恢复流程](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/ufs/core/ufshcd.c#L7714-L7769)先重置设备，随后才尝试启用控制器。因此这个标志既不能证明重编程钩子一定受阻，也不能证明硬件重置成功。

[ICE驱动](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/soc/qcom/ice.c#L339-L387)接收已经封装的密钥，由[SCM调用](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/firmware/qcom_scm.c#L1806-L1827)提交。这个接口只负责设置硬件槽。调用者仍需先取得本轮有效的封装。

`QCOM_SCM_CALL_NORETRY`只限制忙状态下的重试。[安全调用实现](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/firmware/qcom_scm-smc.c#L129-L210)仍会获取信号量。可信端返回`QCOM_SCM_WAITQ_SLEEP`时，调用方会执行没有超时参数的`wait_for_completion`。在`qcom,scm-v1.1`路径上，[中断处理函数](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/firmware/qcom_scm.c#L2567-L2636)会调度工作项唤醒等待者。这些是源码中的依赖关系，尚未测到本机恢复时走哪条分支。

小米的[ICE封装密钥编程路径](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/soc/qcom/ice.c#L365-L374)直接使用QTEE共享内存。[共享内存驱动](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/firmware/qtee_shmbridge.c#L487-L558)先建立内存池，启用共享内存桥成功后才登记默认桥。启用失败时仍可保留内存池并让探测返回成功。驱动还在分配内存前打印一次登记消息。因此设备绑定、分配成功和单条启动日志都不能证明登记完成。

小米公开的[驱动表](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/firmware/qtee_shmbridge.c#L607-L614)没有休眠恢复回调。另一款平台的[高通SCM改动](https://github.com/OnePlusOSS/android_kernel_oneplus_sm8975/commit/1cc304168540ac41e9fba8c34af20b87e5613f46)在普通`restore`阶段重建共享内存登记。恢复出的旧句柄不能证明本次启动已经登记，也不能据此推断piano量产模块的行为。

[实验补丁](../kernel/android-ufs-guard.patch)按[Linux设备依赖](https://docs.kernel.org/6.6/driver-api/device_link.html)安排恢复顺序。厂商驱动须在探测时建立依赖，先恢复安全通信所需的设备，再恢复专用授权设备，最后恢复UFS控制器。授权设备及其依赖不能反过来等待UFS。补丁只检查已有依赖，不给当前设备增加链接。

1. `prepare`返回持有引用的专用平台设备。SCSI主机的父设备必须直接依赖它，链接状态必须是`DL_STATE_ACTIVE`。仅同步探测状态的链接和循环依赖都不接受。
2. 准备时、设备冻结后和恢复授权前，内核都在设备锁内核对驱动绑定和[恢复回调的选择顺序](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/drivers/base/power/main.c#938)。只接受直接调用驱动的`piano_sleep_authorize`或由[平台总线](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/drivers/base/platform.c#1217)转发。电源域、设备类型或设备类接管恢复时拒绝继续。建立快照前还要确认授权设备参加了冻结。
3. 镜像返回后，内核将保护状态设为`PIANO_UFS_LOCKED`。[设备中断恢复](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/drivers/base/power/main.c#759)和[早期回调完成](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/drivers/base/power/main.c#857)后，内核才允许发起一次请求。普通设备可能并发恢复，电源管理层按依赖等待。厂商驱动还须确认本次启动的共享内存、时钟、中断、工作项和独立看门狗均已就绪。
4. 授权设备执行`piano_sleep_authorize`时已持有本设备锁，不能重复获取。`authorize_ufs`接收镜像设备号、隔离映射和SCSI主机。可信端须核对启动身份和单次恢复记录。回调前后分别检查映射队列、设备依赖和主机身份。只有全部通过才能进入`PIANO_UFS_AUTHORIZED`。缺少授权或重复授权都不能放行。所有设备恢复后再检查错误计数。

授权前，内建UFS核心会拒绝启用控制器。对[原厂模块](kernel.md)，保护补丁只能拦截提前到达的重编程钩子，无法确定控制器何时开始重置。厂商驱动需要独立核实重置时序和结果。

用户进程仍被冻结。授权和槽位重编程都必须能在规定时间内完成，不能依赖用户空间监听器或暂时不可用的UFS。尚未确认量产驱动支持这条授权路径，恢复入口保持关闭。

### TrustZone的休眠恢复通知

高通在[Linux 5.10.205的Android存储驱动](https://github.com/LineageOS/android_kernel_nothing_sm8475/commit/55c789e0ee23b591d69e06ff7fea87b02bd7b260)中给`qti_crypto`平台设备登记了`restore`回调。它通过`qcom_scm_hibernate_exit()`通知TrustZone，调用没有传入卷或镜像标识。公开实现没有说明可信端如何认证待恢复镜像、重新授权存储密钥或防止重复恢复。

这个接口的[命令号曾因固件兼容问题调整](https://github.com/LineageOS/android_kernel_nothing_sm8475/commit/a574fc212ea3043401a3dfaba33a76cf5c477dde)。旧编号在[本机Ubuntu内核](https://github.com/yzddmr6/linux-sm8750/blob/e87020348141086978e542fcd9661fbf4359e82a/drivers/firmware/qcom/qcom_scm.h#L133-L139)中对应生成存储密钥。[小米公开的piano源码](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/firmware/qcom_scm.h#L169-L176)没有声明这条恢复通知。不能根据其他平台的命令号调用本机可信固件。

2026-12-29从小米中国版更新包`piano-ota_full-OS4.0.5.0.XPYCNXM-user-17.0-86f6af9e1b.zip`提取同批`boot`、`vendor_boot`、`vendor_dlkm`和`system_dlkm`做[离线检查](../../../kernel/android/gki.md#检查原厂模块)。启动内核为`6.6.118-android15-8-gf72a02f47f4b-abogki551678766-4k`，配置与开发机留存的A槽配置相同。以下结论限于这份更新包。

- 早期UFS和QTEE的48个模块共2860项导入。加入厂商模块和它们依赖的两个系统模块后，去重得到556个模块、30267项导入。两次都未见`qcom_scm_hibernate_exit`的导入和导出。启动内核的符号表中也没找到该名称。
- [平台驱动检查](../../../kernel/android/gki.md#核对恢复回调)在UFS的`ufs_qcom_pltform`中定位到`ufs_qcom_pm_ops`，恢复函数是`ufs_qcom_system_restore`。SCM、共享内存桥、ICE、SMCInvoke和内存对象这五个驱动的`driver.pm`字段均为空。UFS仍可从自己的恢复流程调用`qcom_ice_resume`。

启动时的探测结果无法说明共享内存桥在休眠恢复时会重新登记。允许原厂UFS访问用户数据前，还需确认本次启动的共享内存登记、可信端的单次授权和所有存储密钥的有效性。

### 原厂安全休眠组件与失败处理

[高通公开的安全休眠驱动](https://android.googlesource.com/kernel/msm/+/refs/heads/android-msm-p11-5.15-tm-wear-kr3-dr-p11/drivers/soc/qcom/qcom_secure_hibernation.c)在准备休眠时调用secs2d，配合页面加密及镜像保存钩子。这份代码来自其他设备的5.15分支，不能据此认定本机支持该机制。保护休眠镜像和为/data重新授权是两件事。

普通用户可用`uv run tools/audit-s2d.py 目录`检查可信的原厂副本，需要7z、mtools和GNU strings。目录下放置abl_a.img、uefi_a.img、imagefv_a.img、modem_a.img、解出的boot/kernel和lib/modules。脚本用pyelftools读取单一加载段，用7z解包固件卷，查询调制解调器固件目录、内核和模块中的公开名称。本机A槽三个固件卷共222个文件，ramdisk共449个模块，未匹配公开实现。私有协议、无名称的接口和实际授权结果无法由此判定。

按Android 15的6.6通用内核源码，需要在三个位置处理失败。

1. 发起恢复前完成认证。[software_resume](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/kernel/power/hibernate.c)在PM_RESTORE_PREPARE之前调用[swsusp_check](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/kernel/power/swap.c)，原版发现休眠签名后会写回交换区头。启用实验保护后推迟到`swsusp_read`成功读完镜像再写回。写入sysfs成功也不能证明恢复成功。未经授权不得提交恢复请求，不能依靠通知回调保护原始卷头。
2. 诊断构建须从启动开始禁用休眠。通用内核的nohibernate参数使hibernation_available返回假，同时限制自动恢复、sysfs和[/dev/snapshot](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/kernel/power/user.c)。原版内核的`noresume`只限制自动恢复。[实验补丁](kernel.md)检测到此参数时也拒绝专用入口的请求。两者都不保护普通挂载，不能在有待恢复镜像时直接冷启动。未改动本机参数。
3. 完成镜像切换后，[设备电源管理层](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/drivers/base/power/main.c)会记录设备恢复错误并继续处理其他设备。必须在已休眠的内核里预先实现对受保护请求的拦截，在首次放行前核对授权、密钥对象和硬件槽。失败时保持拦截，禁止普通挂载和日志回放。不能冻结整台UFS控制器后等待同一控制器提供授权数据。尚无本机可验证的授权提供方，未部署内核改动。

### 厂商服务与恢复期间的读写隔离

用普通用户运行`uv run tools/audit-services.py 目录`。目录中的vendor、odm、system_ext分别存放三份原厂镜像的etc目录内容。每份镜像的bin和lib64分别放在同级的分区名加`-bin`和`-libs`目录。另需解出的boot/kernel、Python 3.11以上版本和GNU grep。只扫描可信副本，跳过软链接。

本机A槽共检查136个VINTF XML、250个rc普通文件和bin、lib64下3387个普通文件。QTEEConnector存在客户端库和策略标签，检查范围内没有发现对应的服务声明。KeyMint和qseecomd的rc会在hiberExit时重启服务，未在上述二进制目录中定位到事件发送方。静态搜索不覆盖动态生成的名称、其他分区和可信固件内部协议。

### 不改变分区表时的存储安排

Ubuntu只管理自己的文件。Android侧待验证的方案是在本机userdata内通过[AOSP ImageManager](https://android.googlesource.com/platform/system/fs/fs_mgr/+/157112fcbaa00b6e84c63146cfde249c56cd652c/libfiemap/image_manager.cpp)创建固定镜像，使用独立加密映射。这样两套系统都不需要写入另一套系统的文件系统。当前工具不创建该镜像。

本机vendor_boot的fstab为/data提供F2FS和MIFS两项，均启用wrappedkey_v0，密钥目录位于/metadata。首次挂载前无法假定能读到该目录。必须证明映射可在不挂载休眠中的/data和/metadata时重建，并能验证映射的完整性和新旧版本。OTA、文件系统检查、镜像移动或分区变化都可能使旧记录失效。不得把固定文件地址直接当作可信映射。

ImageManager默认将映射描述保存在/metadata/gsi下。MapAllImages需要读取描述才能建立逻辑设备。计划在正常运行时通过原生接口确认可靠固定和dm-linear映射，再将描述保存在首次挂载前可读的独立位置。描述必须绑定本机、启动版本、卷身份和防回滚计数器。只有校验通过才能创建映射。不能使用需要挂载/data的loop路径。当前没有可验证的早期认证服务，因此不导出物理区段。

SukiSU模块执行时报告实际挂载类型、QTEE模块、设备节点和KeyMint服务可见性。pin-query只对模块自带的android/module/module.prop调用F2FS_IOC_GET_PIN_FILE。成功只说明当前路径接受查询，无法确认固定文件、跨启动重建映射或密钥持久性。开机后服务可见也无法证明早期可用。

### 早期驱动检查

使用普通账户运行`bash tools/audit-ramdisk.sh /path/to/vendor_boot.img`。需要unpack_bootimg、lz4、cpio和kmod。仅处理可信的单段LZ4原厂镜像副本。脚本在临时目录重建模块索引，用modprobe的只读依赖查询比较普通启动和Recovery清单。厂商镜像可能缺少modules.order和内建模块索引，检查范围限于镜像内的可加载模块。

本机A、B槽普通启动清单均已覆盖qcom-scm。按依赖顺序还需要qseecom_proxy、si_core_module、mem_object和smcinvoke_dlkm，Recovery清单已覆盖这四项。静态依赖齐全不代表在该时点加载安全。需核对TrustZone监听器和RPMB服务的接管顺序，确认密钥服务能在首次挂载前运行。当前没有加载驱动或调整原厂清单的安装脚本。

`android/early/early-qtee.patch`只供普通用户在解出的原厂vendor ramdisk副本上使用。进入副本根目录执行`patch -p1 --fuzz=0 < /path/to/android/early/early-qtee.patch`。它在普通modules.load末尾添加四个模块。原厂启用并行加载，清单顺序无法保证服务就绪。两份init补丁都在加载阶段结束后检查四个模块的sysfs目录，仍需验证设备节点、TrustZone通信、RPMB监听器、密钥服务及映射认证。模块目录存在不代表服务成功。不要将这些实验文件刷入实机。

## 原厂可信应用与授权范围

小米公开的[qseecom_proxy.c](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/misc/qseecom_proxy.c)把请求交给注册的驱动。A槽的`smcinvoke_dlkm`导入`qseecom_proxy`提供的`provide_qseecom_kernel_fun_ops`。[Linux QTEE文档](https://docs.kernel.org/tee/qtee.html)说明如何传递对象和调用请求。高通公开的[SM8750目录](https://github.com/qualcomm/qtee-tas/tree/b7f3c1b25149be32791cb7838f7dc0b836a1a7c8/ta/sm8750)列出两个预编译文件，[仓库说明](https://github.com/qualcomm/qtee-tas/blob/b7f3c1b25149be32791cb7838f7dc0b836a1a7c8/README.md)标明使用测试签名。这些资料没有给出本机量产固件认可的休眠服务标识、接口版本或调用规范。该结论仅限这些公开资料和下述离线检查。

[KeyMint V3接口](https://android.googlesource.com/platform/hardware/interfaces/+/0162af698935100a590b7359581ac8b1b80693e5/security/keymint/aidl/aidl_api/android.hardware.security.keymint/3/android/hardware/security/keymint/IKeyMintDevice.aidl)提供`earlyBootEnded`和`convertStorageKeyToEphemeral`。前者标记早期启动期结束，后者需要有效的长期封装。[Resume-on-Reboot](https://source.android.com/docs/core/ota/resume-on-reboot)处理更新重启后的用户凭据恢复。这些接口都没有定义如何让从镜像返回的内核证明身份并消费一次休眠授权。

[KeyMint的启动信任信息交换](https://android.googlesource.com/platform/hardware/interfaces/+/0162af698935100a590b7359581ac8b1b80693e5/security/keymint/aidl/android/hardware/security/keymint/IKeyMintDevice.aidl#913)也有限制。StrongBox可以选择实现`getRootOfTrustChallenge`和`sendRootOfTrust`，TEE对这两个方法必须返回`UNIMPLEMENTED`。支持这组操作时，调用方从StrongBox取得挑战值，用它调用TEE的`getRootOfTrust`取得启动信任数据，再调用StrongBox的`sendRootOfTrust`提交数据。接口未定义休眠卷、快照编号、恢复内核身份或存储授权的消费操作。[临时封装转换](https://android.googlesource.com/platform/hardware/interfaces/+/0162af698935100a590b7359581ac8b1b80693e5/security/keymint/aidl/android/hardware/security/keymint/IKeyMintDevice.aidl#869)还要求有效的长期封装。当前缺少在挂载前可用、并能在用户进程冻结期间确认同一笔记录的原厂接口。

[Android 17的元数据加密代码](https://android.googlesource.com/platform/system/vold/+/6d20a0078c2bcaa2499dc5d032f337bfe1182d9e/MetadataCrypt.cpp#184)复用`wrappedkey_v0`这个dm选项。需分别核对fstab和实际的加密层，不能只看设备映射参数推断封装版本。

在本机A槽的system、system_ext、vendor和odm的VINTF清单中，vendor声明了KeyMint V3、ISecureClock和ISharedSecret。检查到的服务清单没有声明ISecretkeeper或IRebootEscrow。兼容性矩阵会提到可选接口，不能据此推断有正在运行的实现。

[KeyMint接口定义](https://android.googlesource.com/platform/hardware/interfaces/+/0162af698935100a590b7359581ac8b1b80693e5/security/keymint/aidl/android/hardware/security/keymint/IKeyMintDevice.aidl)规定存储密钥的临时封装与本次启动相关。启动内核能取得一次合法封装，仍需证明恢复内核第一次访问数据前能重新取得有效授权。原厂可信应用的调用规范、镜像身份和防重放契约尚未确认。不能把密钥写入EFI卷、报告或模块来传递授权。[UFS恢复检查](kernel.md)保留此限制。
