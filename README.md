# PianoSwitch

小米平板8 Pro（piano）的Ubuntu与HyperOS引导工具。当前提供Visor单次引导请求、撤销和两侧的休眠条件检查。**尚未验证双向休眠恢复，不会自动保存会话、重启或替换引导程序。**

## 检查条件

- Android端用`bash package.sh`生成`private/PianoSwitch-Check.zip`。在SukiSU Nova导入后使用模块卡片的执行按钮。脚本只读检查恢复设备、持久化交换区和存储维护状态。
- Ubuntu端用`sudo bash ubuntu-check.sh`检查启动项、交换区和logind状态。返回2表示仍有阻碍。检测到等待中的进程时需要复查是否持续阻塞。

两个系统分别需要可用的持久休眠介质和早期恢复路径。仅有zram或内核支持disk不足以保留会话。休眠后不得从另一个系统写入已休眠系统挂载的文件系统。调整分区、更新系统、切换内核之前，必须先正常恢复并结束所有待恢复会话。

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
