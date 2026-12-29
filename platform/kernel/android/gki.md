# 原厂UFS模块与Android通用内核

小米公开源码为6.6.57，本机两个槽位的启动内核均为`6.6.118-android15-8-gf72a02f47f4b`。本实验保留同槽的`ufs_qcom`、`ufshcd-crypto-qti`和`qcom_ice`及其依赖，在单独的公开6.6.118源码副本中编译[休眠保护](../../boot/switch/docs/kernel.md)。不混用[小米源码的本地模块](README.md)，不改模块版本或签名策略。

## 2026-12-28至29日的离线检查

下表记录提交`7752f67`中的内核保护版本，完整链接结果只适用于当时的源码和构建输入。

| 检查范围 | 结果 |
| --- | --- |
| A、B槽各自的vendor ramdisk | 每槽44个UFS依赖模块和11个QTEE依赖模块，去重后共48个。2860项导入中，218项由其他模块提供 |
| [android15-6.6-2026-01_r47](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5)的公开接口 | 9314个版本化符号。上述两组依赖在A、B两槽均无缺失或版本冲突 |
| 完整链接 | 由A槽配置派生的6.6.118实验内核与96个模块完成链接。9118项内建导出，合并本次构建的模块后，9314个公开符号全部存在且版本一致。新保护接口均未导出 |
| 实际构建与原厂模块 | 两槽各2860项导入及A槽扩大范围的30267项导入全部匹配。核对了509项受保护导出和两个系统模块的17项导出。与两槽内核分别比较的31个结构均未发现直接布局变化 |
| A槽扩大检查 | ramdisk有449个模块，vendor_dlkm基础镜像有403个，重名298个的导入、导出和硬依赖相同。再加入system_dlkm中的`libarc4`和`rfkill`，去重后556个模块，30267项导入与该公开接口或模块提供者相符 |
| A槽系统模块单独核对 | 原厂96个模块有5206项导入，配套实验模块有5214项。两套各有352项导出。与候选内核及各自同批模块核对版本时均未发现差异 |
| 缺少依赖时 | 从测试目录去掉`ufshcd-crypto-qti.ko`后，检查因缺少`ufshcd_crypto_qti`停止 |
| [android15-6.6.118_r00](https://android.googlesource.com/kernel/common/+/5650aac9411fe9b3462b10d9f038054e94f86cbe)与小米6.6.57的公开接口 | 两槽分别有11项导入找不到对应的10个符号。`ufs_qcom`通过`sched_walt`依赖`vip_sched`和`xr_qi`，缺失项来自这两个模块。QTEE组不受此差异影响 |

启动镜像和系统模块目录都有`zram`与`zsmalloc`。两个目录中的模块版本和导出数量不同，工具分别保留两份。厂商依赖检查只纳入所需的两个系统模块。完整系统模块检查使用独立的提供者清单，两组数量不能相加。扩大检查使用A槽基础分区，未合并OTA快照，不代表升级后的活动分区。B槽的检查仅涉及启动内核和vendor ramdisk。调用关系来自[UFS检查工具](../../boot/switch/tools/audit-ufs-hook.py)，模块调用原厂核心的证据和授权条件见[内核说明](../../boot/switch/docs/kernel.md)。

### 专用授权回调的完整构建

2026-12-29用Clang和LLD 18.1.8编译了[安排恢复顺序的内核代码](../../boot/switch/docs/qtee.md#恢复内核如何等待安全服务)。在通用内核`68323fb3917d`上应用PianoCore提交`90a41a7`中的保护补丁，使用A槽配置并启用`PIANO_SLEEP_GUARD`。实验只包含回调接口，缺少原厂授权驱动。对照组另加下文的三项存储配置。用`c652d32`的工具比较A槽留存内核，用`855f022`的工具核对[小米中国版更新包](../../boot/switch/docs/qtee.md#trustzone的休眠恢复通知)`OS4.0.5.0.XPYCNXM`。

| 离线检查 | 仅启用保护补丁 | 另加三项存储配置 |
| --- | --- | --- |
| 完整链接 | `vmlinux`和96个模块 | `vmlinux`和96个模块 |
| 公开接口和直接布局 | 9314个符号版本一致，31个结构直接布局一致 | 同左 |
| 使用更新包的系统模块核对厂商依赖 | 556个模块、30267项导入均匹配 | 同左 |
| 21条原厂存储声明 | 1条相同，20条缺失 | 4条相同，2条仅别名不同，2条展开后不同，13条缺失 |

仅启用保护补丁时，另核对了更新包中早期48个模块的2860项导入。分别换用原厂和实验构建各自的96个系统模块时，5206项和5214项系统模块导入均匹配。两批模块分别通过各自内核的证书验证。对照组只核对了链接、版本和类型，未验证该组的模块签名。两组都没有在平板上加载。

### 为什么原厂主机只能通过公共接口访问

两个槽位的原厂`ufs_qcom`都向`scsi_host_alloc`请求5400字节私有区。启动内核BTF中内建`struct ufs_hba`为5360字节。分配量相差40字节，仅凭这一差值无法定位哪些字段不同。两槽SCSI模板均为392字节，`Scsi_Host.hostdata`偏移2536字节。模块指令使用的链路状态和加密配置偏移分别为84和4680字节，与启动内核的相应字段一致。这些数值仅描述已检查的构建，代码不会按这些数值访问原厂结构。

[布局工具](check-layout.py)通过pyelftools定位内核链接脚本标出的BTF区间，由bpftool和libbpf读取类型。它分别报告上述原厂数据，再比较两个内核中31个相关结构的大小、直接成员名称、位偏移和位域宽度。检查覆盖UFS、SCSI、读写队列、元数据映射和fscrypt的主密钥及文件密钥引用。结果不涵盖所有嵌套类型、回调语义或私有数据。不要把与模块编译版本不同的内核BTF当作该模块的配套类型表。

## 准备输入

以下命令在ARM64 Ubuntu的`platform/kernel/android`目录执行。使用普通账户和可信的离线副本。完整构建使用Clang、LLVM和LLD 18.1.8、pahole 1.31、GNU make、flex、bison、libelf-dev、libssl-dev和libzstd-dev。接口检查使用uv、Python 3.11以上、kmod、protobuf-compiler、bpftool、curl、GNU patch和Git。模块签名验证另需Perl和OpenSSL 3.5。编译器需能通过`clang`、`ld.lld`和未加版本后缀的`llvm-*`命令找到。

- `BOOT_KERNEL`指向同一槽位从boot镜像取出的未压缩ARM64 Image。`STOCK_MODULES`指向vendor ramdisk的`lib/modules`目录。
- 扩大检查时，`VENDOR_DLKM`指向同槽vendor_dlkm的`lib/modules`目录，`SYSTEM_DLKM`指向同槽system_dlkm内单个内核版本的模块目录。
- 构建目录会含临时签名材料和本地设备数据，禁止上传。实验产物不能用于引导。

```bash
set -euo pipefail
umask 077
export LC_ALL=C
mkdir -p private
work=$(mktemp -d "$PWD/private/gki.XXXXXXXX")
ACK=$work/common
out=$work/out
mkdir "$out"
git clone --depth 1 --branch android15-6.6-2026-01_r47 \
    https://android.googlesource.com/kernel/common "$ACK"
test "$(git -C "$ACK" rev-parse HEAD)" = 68323fb3917dc7f98c929075e8833fb9c2e605b5
"$ACK/scripts/extract-ikconfig" "$BOOT_KERNEL" > "$work/stock.config"
curl -fsSL 'https://android.googlesource.com/platform/external/stg/+/500213372bd4bf228d591cedf769f270b9cc9d73/stg.proto?format=TEXT' |
    base64 -d > "$out/stg.proto"
curl -fsSL 'https://android.googlesource.com/kernel/build/+/6f897fc44f44c099b4418c6bef380de348fa2ddd/abi/flatten_symbol_list.py?format=TEXT' |
    base64 -d > "$work/flatten_symbol_list.py"
```

## 检查原厂模块

[接口工具](check-stock.py)通过kmod读取模块依赖、导入和导出版本，用pyelftools检查ARM64模块的强未定义符号，用AOSP的[STG定义](https://android.googlesource.com/platform/external/stg/+/500213372bd4bf228d591cedf769f270b9cc9d73/stg.proto)和Protobuf读取公开接口。默认只递归检查UFS与QTEE的硬依赖。`storage_module_providers`列出[三条通信和存储依赖](../../boot/switch/docs/qtee.md#注册授权驱动与加载通信模块的先后顺序)。追加模块目录也不能补齐首次挂载前应在ramdisk内的硬依赖。

`scm_hibernate_exit`单独报告[TrustZone的休眠恢复通知](../../boot/switch/docs/qtee.md#trustzone的休眠恢复通知)。`module_provider`和`imported_by`分别给出当前检查范围内导出和导入`qcom_scm_hibernate_exit`的模块。`in_reference`只表示该符号是否出现在本次选用的STG公开接口或候选内核的内建导出中。单独核对系统模块时，结果在`system_image`内。没有此接口的模块仍按原有规则检查全部导入和依赖。

```bash
ref=(--schema "$out/stg.proto" --abi "$ACK/android/abi_gki_aarch64.stg")
uv run check-stock.py "$STOCK_MODULES" "${ref[@]}"
extra=(--all --vendor-dlkm "$VENDOR_DLKM" --system-dlkm "$SYSTEM_DLKM")
uv run check-stock.py "$STOCK_MODULES" "${ref[@]}" "${extra[@]}"
uvx vmlinux-to-elf@1.4.0 "$BOOT_KERNEL" "$work/stock.elf"
uv run check-layout.py "$work/stock.elf" --power "$STOCK_MODULES"
uv run check-layout.py "$work/stock.elf" "$STOCK_MODULES/ufs_qcom.ko"
```

### 核对恢复回调

`--power`从同批启动内核的BTF取得`platform_driver.driver`、`device_driver.pm`和`dev_pm_ops.restore`的位置。工具用pyelftools读取模块中静态对象的长度和ARM64重定位，按探测函数识别每张驱动表，再从表内的指针追到恢复函数。缺少模块、对象大小不同、探测函数不符或无法识别指针目标时停止。UFS平台驱动须引用`ufs_qcom_pm_ops`，并且该表有恢复入口。

结果中的`pm`是驱动静态引用的电源管理表名，`restore`是表内的恢复函数名。`pm`为空表示该字段初始值为零且没有对应的重定位。厂商模块的编译版本可能与同包启动内核不同，检查结果只说明在这组布局下能确认的静态引用。驱动运行时赋值、电源域、通知回调和其他设备代为恢复的情况需要单独核实。

## 构建和复核

依次应用主机工具补丁和两份内核补丁。合并[内核符号清单](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/BUILD.bazel#111)时为每份输入补充分隔换行，再使用[AOSP工具](https://android.googlesource.com/kernel/build/+/6f897fc44f44c099b4418c6bef380de348fa2ddd/abi/flatten_symbol_list.py)生成Kbuild要求的格式。`check-gki.sh`使用原厂配置派生的构建目录，默认两个并发任务。仅有启动镜像时，跳过含`VENDOR_DLKM`和`SYSTEM_DLKM`的两行，并在链接检查中省略`"${extra[@]}"`。

```bash
patch --batch --fuzz=0 -d "$ACK" -p1 < host-libbpf-const.patch
for change in android-pm-guard android-ufs-guard; do
    patch --batch --fuzz=0 -d "$ACK" -p1 < "../../boot/switch/kernel/$change.patch"
done
bash ../../boot/switch/tests/test-pm-build.sh "$ACK" "$work/stock.config"
for list in "$ACK/android/abi_gki_aarch64" "$ACK"/android/abi_gki_aarch64_*; do
    cat "$list"
    printf '\n'
done | python3 "$work/flatten_symbol_list.py" > "$out/abi_symbollist.raw"
cp "$work/stock.config" "$out/.config"
"$ACK/scripts/config" --file "$out/.config" -e PIANO_SLEEP_GUARD
bash check-gki.sh "$ACK" "$out" "$STOCK_MODULES" "${extra[@]}"
"$ACK/scripts/diffconfig" "$work/stock.config" "$out/.config"
uv run check-layout.py "$work/stock.elf" "$STOCK_MODULES/ufs_qcom.ko" --candidate "$out/vmlinux"
```

[链接检查](check-gki.sh)要求保留模块版本、签名保护、符号裁剪、控制流完整性、BTF和SELinux。还要求内建F2FS、文件内联加密、dm-crypt、dm-default-key和UFS加密支持。构建`vmlinux`与模块后，核对元数据映射、文件密钥准备和槽位重编程函数，检查保护代码已链接且未导出给模块，并确认授权注册函数仅位于初始化代码段。`check-stock.py`的`--gki-out "$out"`模式按`modules.order`和`Module.symvers`区分内建符号与模块，核对GKI访问清单、[受保护导出规则](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/kernel/module/main.c#1163)、系统模块提供者和完整STG接口。其中`PKCS#7`标记只说明存在签名。签名和模块访问权限需要分开验证。

## 验证系统模块签名

以下步骤需要同槽的`VENDOR_DLKM`和`SYSTEM_DLKM`。仅检查启动镜像时跳过这一节。

原厂`libarc4`和`rfkill`的17项导出全部属于受保护符号。内核[先验证模块签名](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/kernel/module/signing.c)，再按[签名状态限制导出](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/kernel/module/main.c#1368)。符号版本相同的系统模块也必须与内核签名配套。

[签名工具](check-signatures.py)读取[内核内置的模块证书](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/certs/system_certificates.S)，用[内核原版工具](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/scripts/extract-module-sig.pl)分离模块和签名。它检查数字签名用途、[Linux模块签名格式](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/crypto/asymmetric_keys/pkcs7_verify.c#403)和本机系统模块使用的SHA-256，再用[OpenSSL](https://docs.openssl.org/3.5/man1/openssl-cms/)验证签名、证书链和有效期。只接受这张证书，目录里每个`.ko`都必须通过。模块清单与硬依赖另由接口工具核对。

用普通用户把本次构建的模块写入新建的临时目录。Kbuild只给自己编译的模块签名。`CONFIG_MODULE_SIG_HASH`在这条命令中指定打包算法，保留内核原有的验证策略。

```bash
uv run check-signatures.py "$work/stock.elf" "$SYSTEM_DLKM" --ack "$ACK"
stage=$(mktemp -d "$work/installed.XXXXXXXX")
make -s -j2 -C "$ACK" ARCH=arm64 LLVM=1 O="$out" INSTALL_MOD_PATH="${stage:?}" \
    INSTALL_MOD_STRIP=1 CONFIG_MODULE_SIG_HASH=sha256 modules_install
uv run check-signatures.py "$out/vmlinux" "$stage"/lib/modules/* --ack "$ACK"
uv run check-stock.py "$STOCK_MODULES" "${ref[@]}" --gki-out "$out" --all \
    --vendor-dlkm "$VENDOR_DLKM" --system-dlkm "$stage"/lib/modules/*
```

A槽基础镜像和实验构建各有96个系统模块，文件名集合相同。两套模块分别通过了各自内核的内置模块证书验证。原厂和实验构建的`libarc4`、`rfkill`互换证书后均未通过验证。实验组合保留原厂UFS厂商模块，系统模块按候选内核的构建批次配套。模块版本检查不覆盖全部命名空间、许可证和类型语义。离线结果不涵盖启动镜像信任、设备上的其他密钥来源和实际加载结果。

## 五项原厂存储配置

用上述同槽位的`stock.config`和`stock.elf`分别检查配置和类型。小米6.6.57还需按[小米源码准备步骤](README.md#复现构建)补齐hwid和MCA目录。配置有缺项时仍检查BTF，任一检查发现差异都会让这组命令以非零状态结束。

```bash
config_status=0
bash check-storage.sh "$ACK" "$work/stock.config" || config_status=$?
if ((config_status > 1)); then exit "$config_status"; fi
uv run check-layout.py --storage "$work/stock.elf"
uv run check-layout.py --storage "$work/stock.elf" --candidate "$out/vmlinux"
test "$config_status" -eq 0
```

[配置检查](check-storage.sh)用临时目录运行内核自己的`olddefconfig`。五项均保留为`y`时返回0，有缺项时返回1，输入不符或构建失败时返回2。`undef`表示生成的配置中没有该项。`n`表示选项存在且关闭。两个检查相互独立，启用同名选项仍需核对编译结果。

[存储声明检查](check-layout.py)通过bpftool读取BTF，核对六个结构和十五个函数。它比较结构大小、直接成员的名称、声明类型、位偏移和位域长度，以及函数的返回类型和参数。指针、限定符和数组按嵌套顺序记录。工具另行展开类型别名，比较整数的字节数、位宽、偏移和编码。对结构、联合和枚举只比较类别和名称，遇到`atomic64_t`这类匿名结构则保留别名、类别和大小。

- `changed`收录全部差异，值为`null`表示候选中缺失，其他值显示候选声明。只要有差异就返回1，包括仅别名不同的情况。
- `typedef_only`列出展开后直接声明一致的名称。`resolved_changes`同时给出展开后仍不一致的两份声明，即使同名别名指向不同的整数类型也能发现。

编译优化会影响BTF保留哪些函数。相同的声明无法证明行为相同。

| 原厂选项 | 本机启动内核中可核对的内容 |
| --- | --- |
| `BLOCK_HYBRID_UFS` | `device_hybrid_capable`接收映射目标、底层设备和区段参数，需要核对混合存储能力能否经过映射层传递 |
| `F2FS_FS_HYBRID_UFS` | `f2fs_hybrid_info`为192字节，含两个72字节的`f2fs_die_info`，另有分配范围和回收统计接口 |
| `F2FS_VIP_FILE` | `f2fs_vip_manager`为48字节，分别引用8字节的有序项和4字节的无序项。查找、插入、移除函数均返回`int` |
| `SCSI_DISCARD`和`SCSI_FASTDISCARD` | `xiaomi_fastdiscard_info`为16字节，前两个字段是`u32`。另有`fastunmap_cmd_count`、`multi_unmap_len_max`和队列`max_discard_segments`的相关函数 |

这些对应关系来自原厂配置和公开声明。BTF没有记录每个函数使用的Kconfig条件。尤其是两项SCSI选项，目前不能逐一确定它们控制哪些代码。

### 候选实现与原厂的差异

在单独的6.6.118副本中检查了Rodin的[SCSI多区段回收](https://github.com/omajili-manbu/Xiaomi_Rodin_Kernel_Enhance/commit/5cf6828c3fea7877206f71dbf935fa838321feb4)和[F2FS文件优先级](https://github.com/omajili-manbu/Xiaomi_Rodin_Kernel_Enhance/commit/b3806b99630998ed0e4408caee1d64407039f421)两项改动。SCSI补丁能直接应用。VIP补丁的Kconfig上下文含有另一机型的统计选项，插入位置改用`F2FS_UNFAIR_RWSEM`前的上下文确认。测试保留原厂配置中的CFI和编译警告检查。两个SCSI选项和VIP选项在`olddefconfig`后均为`y`，两项混合存储选项仍为`undef`。

用Clang和LLD 18.1.8部分链接`sd.o`、F2FS内建对象、`blk-sysfs.o`、`dm-table.o`及`dm.o`，用`pahole -J`生成BTF。再用上述完整构建的`vmlinux`复核。A槽与自身比较时21条声明全部一致。候选对象与完整候选内核的差异清单相同，检查均返回1。改用更新包的启动内核作为参照，完整构建的比较结果不变。实验没有运行回收命令。

- 两份`xiaomi_fastdiscard_info`均为16字节，候选的前两个字段为`int`，原厂为`u32`。候选只在SCSI层添加属性，[通用内核的队列属性](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/block/blk-sysfs.c#504)仍是只读。
- 候选用`f2fs_vip_entry`和槽表记录文件，没有原厂的三种VIP结构。`f2fs_vip_bsearch`返回`u32`，原厂返回`int`。
- `typedef_only`列出`f2fs_vip_insert`和`f2fs_vip_remove`。差异来自第二个参数，原厂的`nid_t`和候选的`u32`都是32位无符号整数，[通用内核](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/fs/f2fs/f2fs.h#133)也将`nid_t`定义为`u32`。这两项名称差异不能作为ABI不兼容的证据。

[第三方混合存储代码](https://github.com/ilertnost/android_kernel_xiaomi_sm8750/commit/56daf21c0654474ba01a67653553fc361ec73ce2)只提供文件系统一侧的选项。作者说明存储区域内部布局和分配比例来自自行设计。即使结构总长相同，也不能据此确定本机如何选择存储区域。还需取得与piano匹配的块层能力传递和文件系统分配规则。

用Clang 18.1.8按ARM64布局单独检查该提交的[混合存储头文件](https://github.com/ilertnost/android_kernel_xiaomi_sm8750/blob/56daf21c0654474ba01a67653553fc361ec73ce2/fs/f2fs/hybrid.h#L28-L63)，与A槽内核BTF比较。`f2fs_hybrid_info`在两边都是192字节。偏移152字节处的`large_file_threshold`在原厂为64位，在候选中为32位。原厂的`gc_alloc_mode`从偏移168字节开始，含5个无符号整数，候选在偏移164字节处只存一个。这次检查只读取声明，未把该实现加入构建。

| 同名函数 | 原厂BTF | 第三方头文件 |
| --- | --- | --- |
| `f2fs_hw_support_hybrid` | 只接收文件系统信息 | 另需两个存储区域指针 |
| `f2fs_hw_hybrid_get_avail` | 返回`void`，后两个参数为`unsigned int *` | 返回`int`，后两个参数为`sector_t`和`int *` |
| `f2fs_get_alloc_range` | 后两个参数均为`int` | 第二个参数为存储区域的二级指针，没有第三个参数 |
| `f2fs_update_die_usage` | 共4个参数，第二个为`int` | 共3个参数，第二个为存储区域指针 |
| `f2fs_disable_hybrid` | 返回`int` | 返回`void` |

### 原厂存储属性

先用BTF确认`attribute`、`device_attribute`、`queue_sysfs_entry`、`f2fs_base_attr`和`f2fs_attr`的字段布局。再用GDB读取离线内核中属性组的指针数组，核对成员名称、权限位和回调。A槽与更新包中的9条记录一致。表中权限来自静态声明，实机读写还受挂载状态、权限和SELinux策略限制。

| 属性组和成员 | 原厂声明 | 三项配置的完整候选构建 |
| --- | --- | --- |
| `queue_attrs`的`max_discard_segments` | `0644`，写回调为`queue_max_discard_segments_store` | `0444`，写回调为空 |
| `sd_disk_attrs`的`fastunmap_cmd_count`、`multi_unmap_len_max` | 依次为`0644`、`0444` | 相同 |
| `f2fs_attrs`的`vip_file_enable` | `0644` | 相同 |
| `f2fs_attrs`的`hybrid_die_info`、`hybrid_gc_threshold`、`hybrid_free_ratio` | 依次为`0444`、`0644`、`0644` | 两项混合存储配置缺失 |
| `f2fs_feat_attrs`和`f2fs_sb_feat_attrs`各自的`hybrid` | 均为`0444`，读回调分别为`f2fs_feature_show`和`f2fs_sb_feature_show` | 两项混合存储配置缺失 |

同一更新包的`init_boot`中，静态链接的`init`含有`/sys/fs/f2fs/features/hybrid`、`/metadata/hybrid_enable`和`fs_mgr_is_hybrid_supported`这些字符串。单凭字符串无法确认本次启动走过哪个分支。`vendor_boot`的`first_stage_ramdisk/fstab.qcom`为`/data`列出F2FS和MIFS。[SukiSU诊断包](../../boot/switch/docs/usage.md#检查条件)根据Android实际挂载结果分别报告内核特性、卷特性和挂载选项。

## 实机限制

实际设备采用小米的内核提交和Android Clang r510928。公开源码在执行`olddefconfig`后少了`BLOCK_HYBRID_UFS`、`F2FS_FS_HYBRID_UFS`、`F2FS_VIP_FILE`、`SCSI_DISCARD`和`SCSI_FASTDISCARD`。保护选项另行关闭`HIBERNATION_SNAPSHOT_DEV`。还需核对小米实际源码、模块签名、文件系统行为、硬件密钥路径及恢复时序。公开接口匹配无法证明这些条件成立。
