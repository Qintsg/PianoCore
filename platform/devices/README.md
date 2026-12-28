# 设备适配

| 设备 | 代码与记录 | 已知情况 |
| --- | --- | --- |
| 焦点触控笔Pro、蓝牙 | [本机改动](input/) · [上游蓝牙服务](../../device/bluetooth/) | HID登记后再初始化，笔座确认同一支笔时处理槽位耗尽 |
| 内置红外 | [能力检查](input/#内置红外) | 活动桌面用户可读出LIRC发送能力 |
| 磁吸键盘和触控板 | [上游键盘支持](../../device/keyboard/) · [认证程序](../../device/keyboard/auth/) | 输入设备已登记，原厂认证服务仍有独立故障 |
| 侧边指纹 | [指纹调查和开发记录](fingerprint/) | Android驱动已部分链接，Ubuntu尚未枚举设备 |

## 磁吸键盘

本机使用Nanosic WN8030。用户确认实体键盘及触控板可用，本次开机也能在`/proc/bus/input/devices`找到`Xiaomi Keyboard`和`Xiaomi Touchpad`。重新接入时，触控板可能等到首次实际滑动才登记。

`piano-keyboard-auth.service`调用`/usr/libexec/piano-keyboard-auth`，本次启动注册RPMB监听器时返回`0xffffff9d`。前期用原厂`devauth`完成过单次认证，但重新连接后的自动认证仍未通过。系统沿用设备包提供的服务。普通输入、特殊按键、睡眠唤醒和认证应分别记录。
