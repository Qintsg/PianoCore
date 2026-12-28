# 原厂UFS模块与Android通用内核

小米公开源码为6.6.57，本机两个槽位的启动内核均为`6.6.118-android15-8-gf72a02f47f4b`。本实验保留同槽的`ufs_qcom`、`ufshcd-crypto-qti`和`qcom_ice`及其依赖，在单独的公开6.6.118源码副本中编译[休眠保护](../../boot/switch/docs/kernel.md)。不混用[小米源码的本地模块](README.md)，不改模块版本或签名策略。

## 2026-12-28至29日的离线检查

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

```bash
ref=(--schema "$out/stg.proto" --abi "$ACK/android/abi_gki_aarch64.stg")
uv run check-stock.py "$STOCK_MODULES" "${ref[@]}"
extra=(--all --vendor-dlkm "$VENDOR_DLKM" --system-dlkm "$SYSTEM_DLKM")
uv run check-stock.py "$STOCK_MODULES" "${ref[@]}" "${extra[@]}"
uvx vmlinux-to-elf@1.4.0 "$BOOT_KERNEL" "$work/stock.elf"
uv run check-layout.py "$work/stock.elf" "$STOCK_MODULES/ufs_qcom.ko"
```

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

## 实机限制

实际设备采用小米的内核提交和Android Clang r510928。公开源码在执行`olddefconfig`后少了`BLOCK_HYBRID_UFS`、`F2FS_FS_HYBRID_UFS`、`F2FS_VIP_FILE`、`SCSI_DISCARD`和`SCSI_FASTDISCARD`。保护选项另行关闭`HIBERNATION_SNAPSHOT_DEV`。还需核对小米实际源码、模块签名、文件系统行为、硬件密钥路径及恢复时序。公开接口匹配无法证明这些条件成立。
