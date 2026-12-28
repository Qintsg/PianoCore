# 192GiB分区布局研究

本目录保存离线实验及容量检查工具。目标是在保存两套系统的条件下把Ubuntu从256GiB调整为192GiB，给Android增加64GiB。实机仍使用原布局。

## 为什么要移动EFI

这台平板的排列顺序为`userdata`、`sunuefi_esp`、`sunuefi_root`。只缩小根分区尾部会使空闲区与Android隔着EFI及根分区。SunUEFI的整盘归还功能会移除Ubuntu和EFI，不能用于这个目标。

[演练程序](rehearse.py)使用设备专属GPT副本，要求4096字节逻辑扇区和对应的36分区布局。程序仅在新建的稀疏普通文件中调用sfdisk，检查分区编号、边界、标识和回退。它需要`private/`下的`disk.json`、`first6.raw`和`last5.raw`。这些文件只适用于提供它们的设备。

## 历史结果与限制

- 对原布局的副本分别演练移动EFI和Ubuntu、扩大userdata。实机分区表未变。
- [文件系统演练](test-images.sh)在独立镜像中验证了ext4缩小、复制、扩展以及F2FS容量检查，保留文件系统UUID。测试镜像不包含用户完整系统。该脚本会占用大量磁盘空间，不在默认测试中运行。
- Android 17离线报告给出的目标为288591183872字节，当时ext4的最小估计值约51.67GiB。文件写入会改变该结果，不能作为未来操作许可。
- 仍需验证部分归还后的实机引导、断电处理和内置EFI不可用时的独立恢复路径。Android开始使用新空间后，恢复旧GPT会使两个系统的区域重叠。

## 存储准备组件

[来源记录](module/NOTICE.txt)列出SunUEFI的固定提交和构建产物。[构建脚本](build-module.sh)从`private/sunuefi-tools`读取原版工具、initrc入口和许可，用Bash、jq、zip和BusyBox生成`private/Piano-Storage-Prep-v1.0.zip`。

[模块安装入口](module/customize.sh)会安装维护工具并登记启动配置。安装成功与容量预检通过是两个条件。模块的执行按钮只复查状态，不提交扩容请求。[android-storage.sh](android-storage.sh)用于完整SunUEFI模块的检查与维护，显式选择`install`会改变Android早期配置。以上工具均不属于快速切换的依赖。
