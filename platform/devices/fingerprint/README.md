# 侧边指纹

2026-12-28在Ubuntu内核`7.4.0-rc2-piano113`上查询fprintd，`GetDevices`返回空列表。当前没有可用于Ubuntu登录的指纹设备。

## 已确认的信息

- 本机A槽的`mi_fp.ko`声明了`xiaomi,xiaomi-fp`。小米公开内核的`vendor/piano_perf.config`启用`CONFIG_SIDE_FINGERPRINT`和`CONFIG_FINGERPRINT_MI_FP=m`。
- [fp_platform.c](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/input/fingerprint/mi_fp/fp_platform.c)依赖`get_hw_version_platform`和`get_hw_id_value`。其中的P11分支只对应特定项目和硬件版本，不能据此给piano指定引脚。
- 使用[硬件标识兼容实现](../../kernel/android/hwid/)后，`fp_driver.o`、`fp_platform.o`、`fp_netlink.o`和`fp_input.o`已链接为`mi_fp.o`。这是Android侧的编译结果。

## 后续开发需要的证据

1. 核对本机原厂设备树中传感器型号、供电、复位、中断、引脚复用和唤醒配置，分清侧键输入与指纹采集的依赖。
2. 核对Linux已有的设备驱动、libfprint支持范围和厂商提供的受信任识别接口。只记录接口与状态，禁止收集指纹样本和模板。
3. Ubuntu侧以设备枚举、授权录入和验证、取消操作、屏幕熄灭后唤醒及侧键行为为验收项。没有可用设备前保持原有登录方式。

只读枚举命令如下。

```sh
busctl call net.reactivated.Fprint /net/reactivated/Fprint/Manager net.reactivated.Fprint.Manager GetDevices
```
