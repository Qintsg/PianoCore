# 焦点触控笔Pro与内置红外

适用于`piano-device-support 1.6.7-3`。手写笔补丁基于`yzddmr6/xiaomipad-8pro-mainline`提交`8eb77f92`中的`device/bluetooth/piano-pen-radio.py`。槽位耗尽后的处理参考SunUEFI提交`a25c351`中的`linux/bsp/common/usr/lib/piano/pen-control.py`。本机使用焦点触控笔Pro（M80p）。

| 文件 | 本机用途 |
| --- | --- |
| [73-piano-pen-ready.rules](73-piano-pen-ready.rules) | 放在`/etc/udev/rules.d/`。为蓝牙HID型号`0022:5081`添加笔服务监听的事件标签。 |
| [pen-radio.patch](pen-radio.patch) | 等待笔的蓝牙地址与HID设备匹配后初始化。已配对的笔返回槽位耗尽时，再次核对笔座读出的地址，每次吸附最多重连一次。 |
| [20-piano-pen-radio.conf](20-piano-pen-radio.conf) | 放在`/etc/systemd/system/piano-pen-radio.service.d/`。只替换启动命令，沿用原服务的账户、隔离选项和设备配置。 |

### 部署与检查

部署手写笔服务时让笔保持吸附。升级设备包后，先检查上游是否已修复这两个问题。若仍需补丁，在临时目录用`patch --batch --fuzz=0 --output=piano-pen-radio /usr/libexec/piano/piano-pen-radio /完整路径/pen-radio.patch`生成独立程序，通过`/usr/bin/python3 -m py_compile piano-pen-radio`后，将其以root所有、权限0755安装到`/usr/local/libexec/piano-pen-radio`。原程序保持不变。

规则与服务配置均由root所有，权限0644。用`udevadm verify 73-piano-pen-ready.rules`检查规则，装入上述目录后执行`sudo udevadm control --reload`。用`sudo udevadm trigger --action=change --settle --subsystem-match=hid --sysname-match='0005:0022:5081.*'`更新当前设备。执行`sudo systemctl daemon-reload`和`sudo systemctl restart piano-pen-radio`应用配置。

用`journalctl -b -u piano-pen-radio`检查当次连接，用`/proc/bus/input/devices`确认出现独立的`Piano Focus Pen Pro`。在已吸附状态下，蓝牙FE12特征应保持通知开启。不要把蓝牙地址、配对信息写入补丁。

### 撤销

手写笔恢复原版时，移除上述服务配置及`73-piano-pen-ready.rules`，重新加载udev规则和systemd配置，重启笔服务。确认`systemctl show -p ExecStart piano-pen-radio`指向`/usr/libexec/piano/piano-pen-radio`后，再移除本地程序。

## 离线检查

从本目录执行以下命令。此处只检查文件，不重载服务。

```sh
mkdir -p private
patch --batch --fuzz=0 --output=private/piano-pen-radio ../../../device/bluetooth/piano-pen-radio.py pen-radio.patch
/usr/bin/python3 -m py_compile private/piano-pen-radio
udevadm verify 73-piano-pen-ready.rules
```

本机生成的程序与在用的`/usr/local/libexec/piano-pen-radio`一致。HID规则已通过udev验证。笔已出现独立输入设备，用户反馈Codex窗口内仍有部分点击无效。这个现象需要在应用接收输入事件时单独检查。

## 内置红外

在开发设备已有的访问权限下，`ir-ctl --features`能列出LIRC发射、载波和占空比控制能力，未实际发射信号。可用`getfacl /dev/lirc0`查看当前权限。手写笔适配不会改变红外设备权限。
