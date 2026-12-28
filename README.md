# PianoSwitch

小米平板8 Pro（piano）的Ubuntu与HyperOS引导工具。当前提供Visor单次引导请求、撤销和两侧的休眠条件检查。**尚未验证双向休眠恢复，不会自动保存会话、重启或替换引导程序。**

## 检查条件

### 在Android预留16GiB

`bash package.sh`会另外生成`private/PianoSwitch-Space-16GiB-v1.2.zip`。仅限已确认rescue挂载在/mnt/rescue的piano平板。**在SukiSU Nova导入就会尝试占用16GiB**。需确保/data有至少36GiB可用空间，全程保持供电。目标是独立目录中的`/data/piano-switch/hyperos.img`，程序检查旧目录以防重复分配，不修改原有加密策略，报告保存在`/mnt/rescue/Piano-Space.*`。若创建报告前停止，安装窗口会显示步骤和退出码。模块无开机任务，卸载后文件仍保留。重复导入只检查现有文件。

程序先在私有目录创建匿名临时文件，固定后分配空间，检查移动次数、范围和可用空间。只有通过检查才发布文件。权限、文件级加密、压缩、空洞或不支持的范围标记都可能使操作停止。目录同步失败时可能已发布文件，应检查报告和路径。现阶段只预留空间，未格式化或激活，禁止按物理地址写入。若需释放空间，须确认文件仍为未使用的预留文件，且没有挂接设备、活动交换区和待恢复镜像。

### 无挂载恢复卷实验

先按下文编译unlock、resolve和probe-test。需要f2fs-tools、cryptsetup-bin、dmsetup、openssl、jq、e2fsprogs、util-linux和udev，/var/tmp可用空间须超过60GiB，/run须为tmpfs。

```sh
gcc -O2 -Wall -Wextra -Werror test-fscrypt.c -o private/test-fscrypt
gcc -O2 -Wall -Wextra -Werror -static -s reserve-android.c -o private/reserve-android
gcc -O2 -Wall -Wextra -Werror -DPIANO_LOOP_LAB reserve-android.c -o private/loop-map
sudo bash test-reserve.sh
sudo bash test-reserve.sh --fragmented
sudo bash test-ubuntu-early.sh
```

带`--fragmented`的测试在独立F2FS回环卷中交错分配两个固定文件，要求恢复卷的实际范围超过256段，以覆盖多次FIEMAP查询。脚本在未激活的临时加密交换区内写入511处随机样本，卸载文件系统后重建只读映射，解锁并逐处比较。测试使用临时密钥，不访问实机预留文件。

脚本在44GiB稀疏回环卷中创建F2FS，使用正式预留程序分配16GiB文件，在文件中建立临时LUKS2卷和交换区。实验专用构建只允许在回环设备上输出范围，不进入ZIP。测试卸载F2FS，验证签名和容量后重建只读映射，通过匿名管道解锁并核对交换区。临时密钥留在内存文件系统，退出时清理。该测试只验证普通交换区识别，没有模拟休眠镜像。真实Android还需核对元数据加密层、可靠固定、可信密钥来源、防回滚和镜像完整性。

本机采集使用独立包`private/PianoSwitch-Report-1.1.zip`。仅限rescue位于sda32且挂载到/mnt/rescue的piano平板。Android启动完成后在SukiSU Nova中从本地导入一次，报告写入`/mnt/rescue/Piano-Switch-Report.*`。无需执行按钮或立即重启。检查码2表示休眠条件未满足，采集完整性以报告末行“采集结束”为准。启动计时属性可能缺失，开机后可见的服务不能证明早期解锁成功。

- Android端在构建Visor后用`bash package.sh`生成`private/PianoSwitch.zip`。SukiSU Nova导入不会写EFI。包内的EFI文件仅用于比对。默认执行按钮只检查恢复条件。
- Ubuntu端用`sudo bash ubuntu-check.sh`检查启动项、交换区和logind状态。返回2表示仍有阻碍。检测到等待中的进程时需要复查是否持续阻塞。

两个系统分别需要可用的持久休眠介质和早期恢复路径。仅有zram或内核支持disk不足以保留会话。休眠后不得从另一个系统写入已休眠系统挂载的文件系统。调整分区、更新系统、切换内核之前，必须先正常恢复并结束所有待恢复会话。

`test-ubuntu-early.sh`在/run建立512MiB临时ext4卷，写入256MiB的LUKS2交换区。卸载ext4后按区段重建只读设备，用veritysetup验证密文，再检查卷身份、交换区和损坏的校验树。根哈希只保存在本次实验的内存文件系统中，跨启动认证和防重放仍需可信存储。

## 交替休眠实验

`switch.sh`默认仅检查。实验路径要求两端各有独立的LUKS映射卷、稳定的早期解锁和恢复参数、足够的剩余交换空间及配套Visor。Android需要在[first stage init](https://android.googlesource.com/platform/system/core/+/android16-release/init/first_stage_init.cpp)尝试恢复之前建立映射。普通模块启动时已经错过这个时机。当前包不包含早期解锁程序，也不会创建恢复卷。

只有两端分别通过实际休眠、恢复、解锁和外设测试后，才可由维护者在受保护的安装目录登记本机验证记录。模块不提供该记录。实验路径会登记一次性目标、卸载EFI、请求内核写盘后重启，并在恢复或休眠调用失败返回时尝试清理。该路径直接调用内核，缺少桌面休眠钩子及Android锁屏联动，异常断电后也可能残留请求。不得用于日常设备。详见[内核休眠注意事项](https://docs.kernel.org/power/swsusp.html)。

## 两套恢复卷与早期启动

两套系统各自需要一块启动时能独立访问的加密块设备。Ubuntu使用`/dev/mapper/piano-ubuntu`。HyperOS早期程序需要创建名为`piano-hyperos`的映射并发布块设备节点。识别程序扫描`/dev/block/dm-*`，根据设备号读取sysfs中的映射名称，找不到唯一匹配时停止。每个卷使用独立密钥、LUKS2 UUID、交换区UUID和系统标签。禁止通过另一套系统挂载休眠中的ext4或F2FS，也不能把普通文件的物理区段交给另一系统直接写入。两边即使都看得见同一个文件，也无法保证分配位置、缓存和恢复状态一致。

Ubuntu使用dracut和systemd。早期解锁必须先创建目标映射，内核参数中的`resume=/dev/mapper/piano-ubuntu`指向该映射。切换前同时检查活动交换区、映射和内核实际恢复设备。Android使用单独的早期启动路径。

`first-stage.patch`基于AOSP android16-release的system/core。含/piano的实验构建仅在普通启动时进行只读检查。要求内核未提供disk且恢复设备为0:0。首次挂载前由`piano_probe.h`调用`resolve`检查映射身份和libblkid签名，仅接受普通交换区。遇到S1SUSPEND或未知签名会终止本次init流程，可能触发设备重启。实验路径不写/sys/power/resume，不生成/dev/.piano-resume。缺少/piano时沿用AOSP行为。此保护只覆盖实验分支，不能隔离其他引导入口或恢复后内核的读写。

补丁要求受信任的早期环境在调用前完成UFS设备发现、密钥获取和映射创建，并提供`/piano/resolve`、`/piano/luks.uuid`和`/piano/swap.uuid`。两个文件分别只含36个字符的UUID，不能带换行。不得同时配置原生静态恢复设备参数。标识检查无法验证镜像完整性，实际使用还需要防篡改和防重放机制。项目尚未提供设备端解锁、密钥托管和镜像认证。缺少这些条件时启用补丁可能导致无法开机。补丁仅供离线研究，尚未在原厂Android编译或启动。ZIP不含早期启动补丁。

### Ubuntu分区内预留空间

`reserve.sh`在小米平板8 Pro的Ubuntu根分区创建`/var/lib/piano/hibernate/ubuntu.img`和`hyperos.img`，各预分配16GiB，目录权限0700，文件权限0600。已有目录会阻止重复执行。脚本只预留空间，不设置开机任务。需要释放空间时，应先确认两个文件仍是未使用的预留文件，没有绑定回环设备、交换区或待恢复会话。

ext4可能将预分配范围标为unwritten。绕过文件系统写入不能让ext4得知写入已完成。即使写满文件，物理位置也不能当成永久地址。跨系统直接映射这些区段可能破坏文件系统。Ubuntu原生交换文件可用恢复偏移定位，但当前实验要求独立加密映射，不能把普通交换文件直接用于本项目。

### SunUEFI与Android解锁

[AndroidBoot](https://raw.githubusercontent.com/slwyts/Project-SunUEFI/ae4df5b1970c6fce4ec5d77c791e850326b84268/uefi/components/android-boot/Applications/AndroidBoot/AndroidBoot.c)接收ABL预载的内核、ramdisk和设备树，在交接前释放TrustZone监听器。Visor只传递一次性启动目标。密钥不经过ESP、EFI变量、设备树或内核命令行。

`unlock.c`是早期解锁程序的Linux实验实现。受信任的父进程通过匿名管道传入64字节高熵口令并关闭写端。程序检查LUKS2 UUID，只允许块设备，使用libcryptsetup创建系统专属映射。输入缓冲区锁定在内存中，用完清零。随后由`piano_probe.h`和`resolve`检查映射与交换区。这一步仍需要在Android移植依赖并接入可信密钥服务。当前测试使用临时随机口令，不验证跨启动密钥持久性。

原厂A槽的两个早期ramdisk中能找到QSEE和SMC相关内核模块，但未找到独立的KeyMint服务或cryptsetup程序。仅凭QTEE设备节点无法确认提前解锁可用。实际接入需在挂载用户数据之前建立可信密钥访问，验证受信任启动状态和防重放策略，再向解锁程序提供本系统密钥。不要在已休眠系统的数据卷上尝试解锁实验。

### 首次挂载前的密钥来源

在ARM64主机上用普通用户执行`bash audit-keymint.sh vendor_a.img vendor_ramdisk00`。输入为可信的原厂EROFS镜像和LZ4格式的vendor ramdisk。需要支持`--cat`的dump.erofs、binutils、lz4和cpio。脚本只读取启动配置、动态依赖和UFS模块的调用关系。

本机A槽的vendor.keymint-qti和vendor.qseecomd由`on init`启动，程序和依赖在/vendor。KeyMint依赖Binder和libqtikeymint，qseecomd依赖libQSEEComAPI和libminkdescriptor。[AOSP的恢复检查](https://android.googlesource.com/platform/system/core/+/android16-release/init/first_stage_init.cpp)早于首次挂载。提前加载四个驱动仍缺少此时能调用的可信服务。`vendor.car.hiber=hiberExit`触发的服务重启发生在用户空间，不能保证恢复内核首次访问存储时密钥已可用。

恢复要处理两组密钥。

1. 休眠卷使用独立随机密钥。需要厂商支持的QTEE可信应用和ramdisk客户端，在无需挂载/vendor、/metadata和/data的条件下核验启动身份、卷标识、映射、镜像摘要及单次恢复计数，再解封装并经私有管道交给unlock。尚未确认本机提供此接口。
2. /data的元数据加密和文件加密使用[硬件封装密钥](https://source.android.com/docs/security/features/encryption/hw-wrapped-keys)。[KeyMint](https://android.googlesource.com/platform/hardware/interfaces/+/refs/heads/main/security/keymint/aidl/android/hardware/security/keymint/IKeyMintDevice.aidl)的`convertStorageKeyToEphemeral`用于生成本次启动有效的存储密钥封装。UFS模块中可见`ufshcd_crypto_enable`调用`blk_crypto_reprogram_all_keys`。还需验证恢复内核如何在首次读写前取得本次有效的封装。若休眠文件本身也经过元数据加密，读取镜像前就需要重建该层。

### 原厂KeyMint与UFS恢复检查

用普通用户运行以下命令。三个输入依次为已解出的vendor根目录、vendor ramdisk的模块目录和vendor_dlkm根目录。仅使用同一系统版本、同一槽位的可信镜像。

```sh
uv run audit-ice.py vendorfs lib/modules dlkm > report.json
```

工具用pyelftools分析ELF依赖和模块导入符号，并读取VINTF和安全存储配置。external表示从vendor/lib64及当前入口无法补齐的依赖。报告不模拟Android链接器命名空间，也不覆盖全部动态加载的库。它不会执行镜像中的二进制程序，不能用作启动授权。

本机A槽提供KeyMint V3。libqtikeymint导出convertStorageKeyToEphemeral和earlyBootEnded。KeyMint、qseecomd以及RPMB和文件监听器这四个入口合计涉及30个vendor文件，另需系统链接器、Binder NDK等。原厂gpfspath_oem_config.xml指定/data/vendor/tzstorage/和/mnt/vendor/persist/data/。配置只能说明可访问路径，不能判定某次授权一定访问它们。

首次挂载前应由厂商支持的受信任客户端在ramdisk内完成授权。需在文件系统均未挂载时证明QTEE和RPMB监听器可用、密钥操作不依赖上述文件路径，并由可信端拒绝旧镜像。若HyperOS休眠文件仍经过dm-default-key，还需先取得该层的本次启动封装。不能挂载休眠中的/metadata来读取密钥目录。原厂常规[元数据解锁流程](https://source.android.com/docs/security/features/encryption/metadata)依赖vold和KeyMint。目前未确认独立授权入口。

原厂内核启用UFS BSG和内联加密。449个ramdisk模块与403个vendor_dlkm模块中，仅ufs_qcom.ko直接引用android_rvh_ufs_reprogram_all_keys跟踪点。不能据此排除内核内置回调或固件内部处理。[Android 15的6.6通用UFS驱动](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/drivers/ufs/core/ufshcd-crypto.c)在钩子未接管时调用[通用密钥槽恢复函数](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/block/blk-crypto-profile.c)。后者复用已有密钥对象，编程失败时发出警告，函数没有返回错误码。本机二进制确认存在调用，未验证运行时分支。

恢复内核必须在放行普通读写前确认元数据和所有活动文件加密密钥的封装有效，包括当时未驻留硬件槽的密钥。若启动后封装失效，需要厂商支持的重新授权与更新机制，覆盖内核持有的密钥对象和硬件槽。任一环节未确认时禁止发起恢复。用户空间重启KeyMint无法替代这一步。

### 跨启动重新授权与UFS钩子的边界

用普通用户检查同一槽位的原厂文件。策略来自odm的/etc/selinux，驱动来自vendor ramdisk。需要SETools、uv和Python 3.11以上版本。

```sh
bash audit-storage-policy.sh odm/etc/selinux/precompiled_sepolicy
uv run audit-ufs-hook.py lib/modules/ufs_qcom.ko
```

本机A槽预编译策略中，只有vold对vold_key有convert_storage_key_to_ephemeral权限。keystore能查找KeyMint服务。init没有查到对应授权。离线策略不能证明首次挂载时策略已加载，也不覆盖运行时修改。

[AOSP vold](https://android.googlesource.com/platform/system/vold/+/refs/heads/android16-release/Keystore.cpp)把长期封装交给[Keystore2](https://android.googlesource.com/platform/system/security/+/refs/heads/android16-release/keystore2/src/security_level.rs)检查权限，再调用KeyMint。旧的每次启动封装不满足输入条件。原厂服务导出方法不代表可信应用接受休眠恢复请求。尚未确认无挂载时的长期封装来源、用户凭据授权和防重放机制。恢复用户凭据加密数据仍须满足[用户解锁条件](https://android.googlesource.com/platform/system/vold/+/refs/heads/android16-release/FsCrypt.cpp)。

audit-ufs-hook.py使用pyelftools和Capstone检查原厂ARM64驱动的重定位、回调返回值和分支汇合点。只识别本机验证过的编译形式。输出中的调用方为直接引用，不能证明每次恢复都经过钩子。

| 回调写入的err | 本机ufshcd_crypto_enable的行为 |
| --- | --- |
| -EOPNOTSUPP（-95） | 调用blk_crypto_reprogram_all_keys |
| 0 | 跳过通用调用 |
| 其他错误 | 同样跳过通用调用，错误没有向上传递 |

ufshcd_hba_enable在探测、初始化和控制器复位时均可能执行。钩子只能用于已获授权后的槽位重编程，不能据此判断本次属于休眠恢复。不得在回调内等待依赖同一UFS设备的用户空间服务。

恢复必须在存储请求仍被阻止时完成授权与密钥对象更新。[dm-default-key](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/drivers/md/dm-default-key.c)和[fscrypt](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/fs/crypto/inline_crypt.c)各自持有密钥对象。只更新已占用的槽位会遗漏后续分配使用的对象。控制器恢复路径还必须独立检查更新结果，失败时不得放行读写。当前缺少厂商提供的恢复授权接口和能够传播失败的实机恢复路径，保持自动恢复关闭。

### 原厂安全休眠组件与失败处理

[高通公开的安全休眠驱动](https://android.googlesource.com/kernel/msm/+/refs/heads/android-msm-p11-5.15-tm-wear-kr3-dr-p11/drivers/soc/qcom/qcom_secure_hibernation.c)在准备休眠时调用secs2d，配合页面加密及镜像保存钩子。这份代码来自其他设备的5.15分支，不能据此认定本机支持该机制。保护休眠镜像和为/data重新授权是两件事。

普通用户可用`uv run audit-s2d.py 目录`检查可信的原厂副本，需要7z、mtools和GNU strings。目录下放置abl_a.img、uefi_a.img、imagefv_a.img、modem_a.img、解出的boot/kernel和lib/modules。脚本用pyelftools读取单一加载段，用7z解包固件卷，查询调制解调器固件目录、内核和模块中的公开名称。本机A槽三个固件卷共222个文件，ramdisk共449个模块，未匹配公开实现。私有协议、无名称的接口和实际授权结果无法由此判定。

按Android 15的6.6通用内核源码，需要在三个位置处理失败。

1. 发起恢复前完成认证。[software_resume](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/kernel/power/hibernate.c)在PM_RESTORE_PREPARE之前调用[swsusp_check](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/kernel/power/swap.c)，发现休眠签名后会写回交换区头。写入sysfs成功也不能证明恢复成功。未经授权不得提交恢复请求，不能依靠通知回调保护原始卷头。
2. 诊断构建须从启动开始禁用休眠。通用内核的nohibernate参数使hibernation_available返回假，同时限制自动恢复、sysfs和[/dev/snapshot](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/kernel/power/user.c)。noresume只限制自动恢复。两者都不保护普通挂载，不能在有待恢复镜像时直接冷启动。未改动本机参数。
3. 完成镜像切换后，[设备电源管理层](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/drivers/base/power/main.c)会记录设备恢复错误并继续处理其他设备。必须在已休眠的内核里预先实现对受保护请求的拦截，在首次放行前核对授权、密钥对象和硬件槽。失败时保持拦截，禁止普通挂载和日志回放。不能冻结整台UFS控制器后等待同一控制器提供授权数据。尚无本机可验证的授权提供方，未部署内核改动。

### 厂商服务与恢复期间的读写隔离

用普通用户运行`uv run audit-services.py 目录`。目录中的vendor、odm、system_ext分别存放三份原厂镜像的etc目录内容。每份镜像的bin和lib64分别放在同级的分区名加`-bin`和`-libs`目录。另需解出的boot/kernel、Python 3.11以上版本和GNU grep。只扫描可信副本，跳过软链接。

本机A槽共检查136个VINTF XML、250个rc普通文件和bin、lib64下3387个普通文件。QTEEConnector存在客户端库和策略标签，检查范围内没有发现对应的服务声明。KeyMint和qseecomd的rc会在hiberExit时重启服务，未在上述二进制目录中定位到事件发送方。静态搜索不覆盖动态生成的名称、其他分区和可信固件内部协议。

`sudo bash test-io-gate.sh`只在/run的tmpfs中创建96MiB回环卷。需要Ubuntu的gnudd、cryptsetup、dmsetup、util-linux、procps、udev和cmp。脚本不接收设备路径。临时LUKS2密钥仅用于检测口令成功或失败，底层加密卷已解锁。上层线性映射独立控制请求通行。没有挂载文件系统、激活交换区或进入休眠。

脚本暂停上层映射，发起直接读写并确认进程进入内核等待状态，检查底层样本没有改变。错误口令后分别检查两条路径。

- 在临时软件加密卷上改用error表，排队和新增的读写都应返回EIO。此操作可能导致已挂载文件系统出错，禁止用于实机/data。
- 保持原表暂停，再提交读写。四个请求必须保持等待，直到正确口令通过并恢复映射。随后逐项核对结果。

本机Android内核包含限制内联加密能力降级的诊断信息。[通用内核的映射表检查](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/drivers/md/dm-table.c)会拒绝削弱既有加密能力的新表。[linear](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/drivers/md/dm-linear.c)支持传递加密上下文，[error](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/drivers/md/dm-target.c)没有相同标志。因此Android设计保留原表，在授权失败时保持暂停。

实机要求受保护路径在生成休眠镜像前已停止新请求并排空在途请求，恢复后仍保持暂停。必须单独保证读取休眠镜像和授权不依赖受阻路径。仅在本次授权完成、存储密钥已更新且没有其他通路可绕开隔离时才允许恢复原表。用户空间解冻前必须处理授权失败，不能让系统带着无限等待的请求继续运行。实验只验证通过该映射的直接读写，未验证页缓存、丢弃请求、元数据、旁路访问、断电恢复或原厂内联加密。未在实机安装隔离层。

### Android内核休眠隔离补丁

`android-pm-guard.patch`按GPL-2.0-only提供，仅供内核开发。基于[Android 6.6休眠流程](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/kernel/power/hibernate.c)。目前没有可信固件驱动实现，打开CONFIG_PIANO_SLEEP_GUARD会关闭设备的休眠能力。此补丁没有加入SukiSU安装包。不要将实验内核刷入设备。

启用时要求Device Mapper内建，禁用用户空间快照设备和内核自动恢复。仅接受显式设备、零偏移和重启模式。厂商驱动须在内核初始化期间注册长期有效的只读piano_sleep_ops。注册入口不导出给模块。未注册时hibernation_available返回假。授权过程不接受用户空间写入的成功标志。

| 时机 | 内核动作 | 厂商驱动需要保证的条件 |
| --- | --- | --- |
| 冻结可冻结线程后、dpm_prepare前 | select_data选择设备，dm_suspend暂停原表并排空已提交请求，持有设备引用 | 镜像、授权服务和故障处理能独立访问。所有受保护读写经过这一映射。prepare再次检查拓扑和本次授权 |
| 写完镜像后 | seal提交本次镜像的认证信息，保持数据卷暂停 | 授权绑定本机、启动版本、卷身份、镜像内容和防重放计数。只接受完整落盘的镜像 |
| 新启动内核收到恢复请求时 | authenticate先于swsusp_check，错误向sysfs调用者返回 | 在首次挂载前验证镜像，防止检查后内容被替换。引导端必须在失败时停止后续挂载 |
| 恢复内核完成设备恢复、解冻进程前 | 检查恢复错误及三类设备恢复失败计数，调用refresh，成功才dm_resume | 从可信端核对本次启动并消费授权，更新元数据、文件加密对象及硬件槽，不能信任镜像中的旧授权 |
| 原内核取消休眠 | cancel撤销未完成事务后恢复原表 | 只允许原会话回退。无法撤销、提交失败或恢复失败时，quarantine必须保持隔离并转入不可返回的故障处理 |

跨启动的授权状态必须由安全固件管理。新内核中普通内存里的验证结果会被休眠镜像覆盖。KeyMint的[earlyBootEnded](https://android.googlesource.com/platform/hardware/interfaces/+/refs/heads/main/security/keymint/aidl/android/hardware/security/keymint/IKeyMintDevice.aidl)限制早期密钥使用时段。[Resume-on-Reboot](https://source.android.com/docs/core/ota/resume-on-reboot)用于更新重启后的用户数据解锁。两者均未提供本项目需要的镜像授权和恢复内核密钥更新协议。仍需厂商提供支持此流程的可信应用和调用规范。

存在实际死锁风险。冻结期间不能等待vold、Binder服务或受保护映射。若设备恢复回调必须访问暂停的卷，也会阻塞。设备失败计数只能辅助诊断，厂商驱动还须逐项确认密钥可用。目前未验证挂载中的F2FS、缓存回写、旁路访问、设备复位及故障处理。独立镜像路径仍未落实。first-stage.patch继续只读检查，不发起恢复。

在一次性干净的Android 6.6源码副本上，以普通用户执行下列命令。第一个参数是源码目录，第二个参数是原厂内核配置副本。需GNU patch、LLVM、LLD、make和内核编译依赖。脚本使用独立输出目录，不生成可刷写镜像。

```sh
patch -d "$KERNEL_SRC" -p1 --fuzz=0 --no-backup-if-mismatch < android-pm-guard.patch
bash test-pm-build.sh "$KERNEL_SRC" "$PIANO_CONFIG"
```

本机A槽内核为6.6.118。使用其配置，在[Android 6.6.111通用内核源码](https://github.com/aosp-mirror/kernel_common/tree/e148935a1d484f8a9a0742acbb22ca966f8067df)上分别关闭和开启补丁，编译休眠、交换区、快照、设备电源管理和Device Mapper对象。已检查部分链接及缺少授权驱动时的条件分支。完整内核链接、原厂模块兼容性和实机恢复尚未验证。

### 不改变分区表时的存储安排

Ubuntu只管理自己的文件。Android侧待验证的方案是在本机userdata内通过[AOSP ImageManager](https://android.googlesource.com/platform/system/core/+/f106650b04706705683f60ca4fc4cbfad0f8fb05/fs_mgr/libfiemap/image_manager.cpp)创建固定镜像，使用独立加密映射。这样两套系统都不需要写入另一套系统的文件系统。当前工具不创建该镜像。

本机vendor_boot的fstab为/data提供F2FS和MIFS两项，均启用wrappedkey_v0，密钥目录位于/metadata。首次挂载前无法假定能读到该目录。必须证明映射可在不挂载休眠中的/data和/metadata时重建，并能验证映射的完整性和新旧版本。OTA、文件系统检查、镜像移动或分区变化都可能使旧记录失效。不得把固定文件地址直接当作可信映射。

ImageManager默认将映射描述保存在/metadata/gsi下。MapAllImages需要读取描述才能建立逻辑设备。计划在正常运行时通过原生接口确认可靠固定和dm-linear映射，再将描述保存在首次挂载前可读的独立位置。描述必须绑定本机、启动版本、卷身份和防回滚计数器。只有校验通过才能创建映射。不能使用需要挂载/data的loop路径。当前没有可验证的早期认证服务，因此不导出物理区段。

SukiSU模块执行时报告实际挂载类型、QTEE模块、设备节点和KeyMint服务可见性。pin-query只对模块自带的module.prop调用F2FS_IOC_GET_PIN_FILE。成功只说明当前路径接受查询，无法确认固定文件、跨启动重建映射或密钥持久性。开机后服务可见也无法证明早期可用。

### 核对早期驱动

在Ubuntu安装f2fs-tools、e2fsprogs和util-linux后可运行`sudo bash test-pin.sh`。脚本在/run的临时F2FS回环卷上固定128MiB文件，写入三个位置，卸载后重新只读挂载，比较固定标记、文件范围和样本内容。测试不接触Android分区，不证明Android的加密映射能在首次挂载前重建。

使用普通账户运行`bash audit-ramdisk.sh /path/to/vendor_boot.img`。需要unpack_bootimg、lz4、cpio和kmod。仅处理可信的单段LZ4原厂镜像副本。脚本在临时目录重建模块索引，用modprobe的只读依赖查询比较普通启动和Recovery清单。厂商镜像可能缺少modules.order和内建模块索引，检查范围限于镜像内的可加载模块。

本机A、B槽普通启动清单均已覆盖qcom-scm。按依赖顺序还需要qseecom_proxy、si_core_module、mem_object和smcinvoke_dlkm，Recovery清单已覆盖这四项。静态依赖齐全不代表在该时点加载安全。需核对TrustZone监听器和RPMB服务的接管顺序，确认密钥服务能在首次挂载前运行。当前没有加载驱动或调整原厂清单的安装脚本。

### 早期加载与共享卷实验

`early-qtee.patch`只供普通用户在解出的原厂vendor ramdisk副本上使用。进入副本根目录执行`patch -p1 --fuzz=0 < /path/to/early-qtee.patch`。它在普通modules.load末尾添加四个模块。原厂启用并行加载，清单顺序无法保证服务就绪。first-stage.patch在加载阶段结束后检查四个模块的sysfs目录，仍需验证设备节点、TrustZone通信、RPMB监听器、密钥服务及映射认证。模块目录存在不代表服务成功。不要将这些实验文件刷入实机。

在ARM64 Ubuntu运行`bash package.sh`构建后，使用`sudo bash test-handoff.sh`可在/run的临时文件上测试。需要OpenSSL 3、jq、dmsetup、exfatprogs、util-linux及BusyBox。脚本为4KiB扇区回环设备生成当次实验的Ed25519密钥和映射描述，检查签名、启动标识、容量、范围、卷身份和版本，再建立只读dm-linear设备并读回全部内容。实验以进程内预期值检查版本，未接入硬件计数器。密钥仅用于本次测试。实验未读取真实Android文件地址，也不提供可用于实机的启动凭据。

未来的共享卷约定GPT名称为`piano_share`，只存放文档、下载和媒体。切换前须自行关闭应用并完整卸载。switch.sh识别到该卷时通过hold-share独占块设备，直到切换进程结束。测试覆盖挂载时拒绝切换、持有期间拒绝重新挂载以及释放后重新挂载。该约定仅适用于直接挂载的独立分区。不能把同一底层区域通过别名重新映射，也不能在休眠期间保留另一个系统的挂载。模块不会创建、自动挂载或自动卸载共享卷。Android内部卷挂载权限和UniXNU的文件系统支持仍需分别验证。

### 加密卷测试

需要ARM64 Ubuntu、GCC、G++、libblkid-dev、uuid-dev、libcryptsetup-dev、cryptsetup-bin、udev和util-linux。在ext4的/var/tmp中需要超过40GiB可用空间，/run应为tmpfs。检查脚本后在项目目录运行。

```sh
mkdir -p private
gcc -O2 -Wall -Wextra -Werror unlock.c -lcryptsetup -luuid -o private/unlock
gcc -O2 -Wall -Wextra -Werror -static resolve.c -lblkid -luuid -o private/resolve
g++ -std=c++17 -O2 -Wall -Wextra -Werror probe-test.cpp -o private/probe-test
sudo bash test-volumes.sh
```

测试临时预分配两个16GiB文件并建立真实LUKS2映射。脚本检查交叉解锁失败、重开后身份不变、错卷拒绝和普通交换区识别，结束后关闭映射并清理文件。全程不激活交换区。这里的16GiB只用于测试，实际容量还要考虑已用交换空间。该测试没有生成休眠镜像，也没有验证真实恢复。

## 构建与测试

在ARM64 Ubuntu安装GNU-EFI、GCC、binutils、make、patch、mtools、dosfstools、BusyBox、zip和jq。准备[Visor上游](https://github.com/IO-ZetZor/Visor-BootManager)源码，包含提交`71a05b5945e37903cfeeaf69c76220fdf5861ac9`。

```sh
bash build-visor.sh /path/to/Visor-BootManager
bash test-esp.sh /path/to/esp.img
```

测试使用512MiB FAT镜像的内存副本。另一个测试`test-request.sh`仅接受来自`/dev/shm/piano-switch.*/loop.img`的回环FAT挂载点，需要对该副本有写权限。它会临时替换副本内的加载器，再恢复原文件。镜像含设备信息，请勿上传。

## 单次引导协议

实验补丁只接受两个入口，标识为`ubuntu`和`hyperos`。为防止不匹配的引导器接收请求，脚本要求目标加载器与本次构建相同。当前构建尚未在真机上验证，请勿直接替换实机EFI。下面的命令用于已经挂载的测试副本。

```sh
sh esp-request.sh arm ubuntu /path/to/test-esp
sh esp-request.sh cancel ubuntu /path/to/test-esp
```

请求文件`EFI/visor/next-os.once`只含目标标识和一个LF。请求工具拒绝覆盖已有请求。Visor在确认删除后才采用该目标，标准EFI一次性请求优先。写入后必须卸载EFI卷。切换失败时应在下一次启动前撤销请求。未经修改的Visor不消费该文件。

项目使用BSD-2-Clause许可。Visor相关代码的原始许可见[Visor-LICENSE.txt](Visor-LICENSE.txt)。
