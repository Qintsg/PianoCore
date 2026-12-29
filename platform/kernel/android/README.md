# 小米Android内核实验

本目录补齐`piano-w-oss`构建时缺少的硬件标识接口。休眠流程和UFS控制器改动在[切换器内核目录](../../boot/switch/kernel/)，Ubuntu使用[上游内核记录](../../../kernel/source.json)。本目录的构建不安装内核，也不生成可刷写镜像。

[通用内核与原厂模块](gki.md)记录另一项实验。它保留同槽原厂UFS模块，使用公开6.6.118源码核对模块依赖、结构布局和休眠保护逻辑。[五项原厂存储配置](gki.md#五项原厂存储配置)分别检查Kconfig能否保留选项，以及候选内核中能否找到对应的类型和函数。

## 硬件标识

[小米公开的piano分支](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/tree/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71)在`drivers/misc/Kconfig`引用`drivers/misc/hwid/Kconfig`，同时将整个子目录列入`.gitignore`。`vendor/sun_perf.config`把`CONFIG_MI_HARDWARE_ID`设为模块。[hwid](hwid/)按这份源码中各调用者的声明和本机A槽`hwid.ko`的公开接口重新实现。四个模块参数只读，不生成设备序列号。

小米源码`include/dt-bindings/arm/qcom,ids.h`区分SUN（618）和SUNP（639）。原厂模块的`product_name_get`只在618和项目编号9的组合下返回`piano`。本机Ubuntu读到639，兼容驱动保留原表，未登记的组合返回`unknown`。Android启动时真实传入的项目编号、SoC值和功能表现仍待确认。

## 复现构建

在ARM64 Ubuntu上准备LLVM、LLD、make、GNU patch、kmod、pahole、flex、bison、libelf-dev、libssl-dev及内核构建依赖。下列命令从本目录执行。`XIAOMI`和`MCA`分别指向包含表中提交的本地Git仓库。`PIANO_CONFIG`指向本机离线提取的Android内核配置，`STOCK_MODULES`指向同一套vendor ramdisk解包后的`lib/modules`。

| 输入 | 固定提交 | 使用范围 |
| --- | --- | --- |
| 小米平板8 Pro内核 | `45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71` | 6.6.57源码和性能版配置 |
| [MCA公开源码](https://github.com/xiaomi-onyx-dev/android_kernel_xiaomi_sm8735/tree/09a5a2714470988d6a84f4b3677754af1479b037/drivers/power/supply/mca) | `09a5a2714470988d6a84f4b3677754af1479b037` | 补充小米源码树中悬空软链接所需的Kconfig和构建目录，未部署到设备 |

```bash
set -euo pipefail
mkdir -p private
work=$(mktemp -d "$PWD/private/source.XXXXXXXX")
KERNEL_SRC=$work/platform/kernel
mca=$work/vendor/xiaomi/proprietary/mca
mkdir -p "$KERNEL_SRC" "$mca/driver"
git -C "$XIAOMI" archive 45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71 | tar -x -C "$KERNEL_SRC"
git -C "$MCA" archive 09a5a2714470988d6a84f4b3677754af1479b037 drivers/power/supply/mca |
    tar -x -C "$mca/driver" --strip-components=3
ln -s driver/mca/include "$mca/include"
test -s "$KERNEL_SRC/drivers/power/supply/mca/Kconfig"
cp -R hwid "$KERNEL_SRC/drivers/misc/hwid"
patch -d "$KERNEL_SRC" -p1 --fuzz=0 < host-libbpf-const.patch
for change in android-pm-guard android-ufs-guard; do
    patch -d "$KERNEL_SRC" -p1 --fuzz=0 < "../../boot/switch/kernel/$change.patch"
done
bash ../../boot/switch/tests/test-pm-build.sh "$KERNEL_SRC" "$PIANO_CONFIG"
bash check-build.sh "$KERNEL_SRC" "$STOCK_MODULES"
```

`host-libbpf-const.patch`保留主机端`strchr`结果的const限定。检查脚本在独立目录合并`gki_defconfig`、`sun_perf.config`和`piano_perf.config`。它构建硬件标识、SoC信息、指纹、USB、GPIO、音频和存储相关对象，用kmod读取原厂符号版本，任一差异都会让检查失败。

## 2026-12-28的结果

| 检查 | 结果 |
| --- | --- |
| 原厂A槽启动内核及模块 | 内核6.6.118，`hwid.ko`的vermagic来自6.6.57 |
| `hwid` | 9个导出符号版本、4个参数类型及`socinfo_get_id`与原厂一致 |
| 调用者 | 7处调用者通过编译，指纹驱动`mi_fp.o`通过部分链接 |
| `qcom_ice` | 9个导出符号版本一致 |
| `ufshcd_qti_hba_init_crypto_capabilities` | 原厂`0xb8fafb01`，使用pahole的本地构建为`0xf0dc2f2c`。完整兼容性检查返回失败 |

UFS符号涉及`struct ufs_hba`及它引用的类型。用LLVM 18和21复核时，本地导出均为`0xf0dc2f2c`。本机的原厂模块包含独立的主机分配、控制器启动和内联加密实现。保留整组原厂模块和内核版本检查，不要把本目录的模块装进原厂系统。原厂授权和恢复条件见[内核隔离说明](../../boot/switch/docs/kernel.md)。

## 2026-12-29的QTEE通信检查

沿用上表的小米内核、MCA和三份配置，启用`90a41a7`中的休眠保护，用Clang和LLD 18.1.8编译下表的8个ARM64对象。外部对象`smcinvoke_dlkm.o`使用[piano-LAB的Kbuild](https://github.com/piano-LAB/android_kernel_xiaomi_sm8750-modules/blob/c342162f7a54c14e13b9872962d341f47004bf75/qcom/opensource/securemsm-kernel/Kbuild#L33-L48)和[SI Core配置](https://github.com/piano-LAB/android_kernel_xiaomi_sm8750-modules/blob/c342162f7a54c14e13b9872962d341f47004bf75/qcom/opensource/securemsm-kernel/config/sec-kernel_defconfig_si_core.conf#L4)，选中`si_core_xts`。编译时，`qseecom_api.h`和`qseecom.h`均提示该头文件将弃用。

| 调用方 | 这组对象中提供直接调用目标的对象 |
| --- | --- |
| `ufs_qcom` | `ufshcd-crypto-qti`、`qcom_ice` |
| `ufshcd-crypto-qti` | `qcom_ice` |
| `qcom_ice` | `qcom-scm` |
| `smcinvoke_dlkm` | `si_core_module`、`mem_object`、`qseecom_proxy`、`qcom-scm` |
| `mem_object` | `si_core_module`、`qcom-scm` |
| `si_core_module` | `qseecom_proxy`、`qcom-scm` |

用pyelftools 0.33读取ELF符号表和可执行段的重定位记录。将未定义的全局符号与组内其他对象的定义及`__export_symbol_`声明配对，再检查`R_AARCH64_CALL26`或`R_AARCH64_JUMP26`。按调用对象和目标符号去重，共41项。这里只检查组内直接引用，未链接成可加载的原厂模块。

例如，`smcinvoke_dlkm`向代理登记回调，`si_core_module`通过同一代理处理旧式监听器请求。登记的[旧式监听器回调](https://github.com/piano-LAB/android_kernel_xiaomi_sm8750-modules/blob/c342162f7a54c14e13b9872962d341f47004bf75/qcom/opensource/securemsm-kernel/smcinvoke/si_core_xts/qseecom.c#L221-L239)直接返回`-EOPNOTSUPP`。[对象回调另有等待条件](../../boot/switch/docs/qtee.md#qtee请求在等谁)。恢复内核仍需要厂商确认授权服务能在用户进程冻结时完成请求。
