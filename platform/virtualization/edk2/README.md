# ARM64来宾的EDK II固件

[firmware.fd](firmware.fd)来自Ubuntu软件包`gunyahvm 1.8.0-1`的`/usr/share/gunyahvm/windows/firmware.fd`。它用于虚拟机内部，宿主的EFI入口见[相邻目录](../gunyah/)。这两个文件用途不同，不能互相替换。

- 发行包和版本记录见[ubuntu/gunyahvm.json](../../../ubuntu/gunyahvm.json)。
- [构建锁定文件](../../../tools/windows.lock.json)记录了`0.1.90c4d52.piano1`的EDK II来源、工具链及产物。固件基于Droid-VM/edk2-gunyah的`90c4d52`，包含[上游记录的DMA改动](../../../device/virtualization/windows/NOTICE)。
- [构建程序](../../../tools/build-windows-assets.py)和[输入下载工具](../../../tools/fetch-windows-inputs.py)由上游维护。更换固件前应检查版本、来源、许可和可复现性。
- 本次确认仓库文件与锁定文件中的`artifacts["firmware.fd"]`一致。[随包许可](firmware.fd.license)和[各组件许可](licenses/)随固件保留。

这里仅收录通用固件。每台虚拟机的系统盘、变量存储、激活信息和用户数据保存在本机。
