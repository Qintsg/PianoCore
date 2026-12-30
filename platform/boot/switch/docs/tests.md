# 本地测试

从`platform/boot/switch`目录执行。先用普通用户运行`make check`。需要挂载的测试使用临时卷，会占用大量空间。不要让两个卷测试并行运行。

### 正常重启切换

按[正常切换说明](cold.md)准备和打包，运行`bash tests/test-cold.sh "$ESP_IMAGE"`。使用设备自己的ESP副本，确认BusyBox和Ubuntu两端都能识别并撤销精确的临时配置，且拒绝另一项启动请求、未知主题、未知暂存文件及引导文件缺失。脚本退出前用只读方式检查FAT。Ubuntu桌面入口的“只检查切换条件”独立于这项测试。

### 两个ARM64会话交替休眠

在ARM64 Ubuntu上，用与当前系统模块匹配的、普通用户可读的ARM64内核Image。实测版本是`7.4.0-rc2-piano113`。可从本机配置的软件源下载同版内核包，在临时目录用`dpkg-deb -x`解包。脚本用`modinfo`从当前系统找出libmd5、dm-mod和dm-crypt三个模块。

除下节的编译依赖，还需要QEMU的`qemu-system-aarch64`、静态BusyBox、dracut-core、cpio、kmod、uuid-runtime、dmsetup、SQLite、jq、e2fsprogs和可用的tmpfs。以普通用户执行，参数只接受内核文件。测试在`/dev/shm`创建私有临时目录，退出时清理。

```sh
bash tests/test-arm64-sleep.sh "$KERNEL_IMAGE"
```

[测试脚本](../tests/test-arm64-sleep.sh)给每次启动分配512MiB内存和一个虚拟CPU。768MiB的ext4磁盘镜像容纳两份256MiB文件和文件系统开销。文件大小由[loop-map的实验模式](../android/native/reserve-android.c)限定。虚拟磁盘和LUKS2都使用4KiB扇区，与开发机的UFS逻辑扇区大小一致。

1. 准备阶段把两份独立的LUKS2卷复制到ext4，设置不可变属性后各自通过FIEMAP取得范围。卸载后，主机检查范围是否完整、越界或重叠，再分别生成dm-linear表。
2. [虚拟机里的init](../tests/arm64-sleep-init.sh)在后续四次启动中只接入这块ext4磁盘，挂载前按各自的范围重建映射。它用项目的`unlock`打开卷，用`resolve`区分普通交换区和休眠镜像。
3. Ubuntu会话确认原设备被占用后，通过独立的设备映射挂载ext4。普通区域按原位置映射，两份休眠文件所在的范围使用`error`目标。测试要求读取每个文件的首块都返回I/O错误，普通文件则能通过同一个文件描述符在休眠前后连续写入。恢复后卸载并只读重挂，检查两次写入的内容。另一套会话不挂载ext4。
4. 两个会话依次在SQLite内存库中开启事务，插入各自的随机值，在提交前写出休眠镜像并退出QEMU。随后分别以新进程启动同版内核，重新解锁。恢复后不能重新执行建表和插入步骤。原连接提交事务，查询结果必须分别匹配休眠前的值。关闭交换区后还要验证休眠签名已清除，最后只读检查ext4。

`ubuntu`和`hyperos`是卷标签。两个会话均运行Linux。测试信任主机生成的临时initramfs，其中包含本次卷口令与范围表。不要把它复制到实机。实验中的不可变属性不能防止特权进程改动文件。实机还需解决范围固定、镜像认证和防重放、[Android原厂授权](qtee.md)以及休眠期间其他系统对数据卷的访问隔离。

### 加密卷测试

需要ARM64 Ubuntu、GCC、G++、libblkid-dev、uuid-dev、libcryptsetup-dev、cryptsetup-bin、udev和util-linux。在ext4的/var/tmp中需要超过40GiB可用空间，/run应为tmpfs。检查脚本后在项目目录运行。

```sh
mkdir -p private
gcc -O2 -Wall -Wextra -Werror src/unlock.c -lcryptsetup -luuid -o private/unlock
gcc -O2 -Wall -Wextra -Werror -static src/resolve.c -lblkid -luuid -o private/resolve
g++ -Isrc -std=c++17 -O2 -Wall -Wextra -Werror tests/probe-test.cpp -o private/probe-test
sudo bash tests/test-volumes.sh
```

测试临时预分配两个16GiB文件并建立真实LUKS2映射。脚本检查交叉解锁失败、重开后身份不变、错卷拒绝和普通交换区识别，结束后关闭映射并清理文件。全程不激活交换区。这里的16GiB只用于测试，实际容量还要考虑已用交换空间。该测试没有生成休眠镜像，也没有验证真实恢复。

### 无挂载恢复卷实验

需要f2fs-tools、cryptsetup-bin、dmsetup、openssl、jq、e2fsprogs、util-linux和udev，/var/tmp可用空间须超过60GiB，/run须为tmpfs。

```sh
gcc -O2 -Wall -Wextra -Werror tests/test-fscrypt.c -o private/test-fscrypt
gcc -O2 -Wall -Wextra -Werror -static -s android/native/reserve-android.c -o private/reserve-android
gcc -O2 -Wall -Wextra -Werror -DPIANO_LOOP_LAB android/native/reserve-android.c -o private/loop-map
sudo bash tests/test-reserve.sh
sudo bash tests/test-reserve.sh --fragmented
sudo bash tests/test-ubuntu-early.sh
```

带`--fragmented`的测试在独立F2FS回环卷中交错分配两个固定文件，要求恢复卷的实际范围超过256段，以覆盖多次FIEMAP查询。脚本在未激活的临时加密交换区内写入511处随机样本，卸载文件系统后重建只读映射，解锁并逐处比较。测试使用临时密钥，不访问实机预留文件。

脚本在44GiB稀疏回环卷中创建F2FS，使用正式预留程序分配16GiB文件，在文件中建立临时LUKS2卷和交换区。实验专用构建只允许在回环设备上输出范围，不进入ZIP。测试卸载F2FS，验证签名和容量后重建只读映射，通过匿名管道解锁并核对交换区。临时密钥留在内存文件系统，退出时清理。该测试只验证普通交换区识别，没有模拟休眠镜像。真实Android还需核对元数据加密层、可靠固定、可信密钥来源、防回滚和镜像完整性。

`tests/test-ubuntu-early.sh`在/run建立512MiB临时ext4卷，写入256MiB的LUKS2交换区。卸载ext4后按区段重建只读设备，用veritysetup验证密文，再检查卷身份、交换区和损坏的校验树。根哈希只保存在本次实验的内存文件系统中，跨启动认证和防重放仍需可信存储。

### 核对早期驱动

在Ubuntu安装f2fs-tools、e2fsprogs和util-linux后可运行`sudo bash tests/test-pin.sh`。脚本在/run的临时F2FS回环卷上固定128MiB文件，写入三个位置，卸载后重新只读挂载，比较固定标记、文件范围和样本内容。测试不接触Android分区，不证明Android的加密映射能在首次挂载前重建。

## 存储特征与UFS电源目标

`make check`编译并运行`storage-report`。它用glibc读取本进程的挂载表，通过设备号定位[内核登记的块设备](https://docs.kernel.org/filesystems/sysfs.html)。[超级块名称](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/fs/super.c#1541)决定[卷属性目录](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/fs/f2fs/sysfs.c#1875)。[内核特性](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/fs/f2fs/sysfs.c#966)与[卷特性](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/fs/f2fs/sysfs.c#1010)分别读取，遇到未知值时保留无法确认的结果。

在空目录中分别解开`make report`和`make modules`生成的同名报告包，比较文件名和内容。以普通用户运行包内的`storage-report`和`ufs-report.sh`。这两个检查程序不读写块设备内容，也不触发文件固定操作。2026-12-29在Ubuntu 26.04的`7.4.0-rc2-piano113`上，两种构建的报告包解压后内容相同。当前系统没有可见的F2FS特性节点和唯一的`/data`记录，两项都报告无法确认。Android的实际卷特性和挂载结果还需在对应系统核对。

`busybox sh android/module/ufs-report.sh`读取[系统休眠与运行时电源目标](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/drivers/ufs/core/ufs-sysfs.c)。本机Ubuntu用sh与BusyBox分别读到系统目标为`SLEEP`和`HIBERN8`。从实际构建的报告ZIP中取出脚本再运行，strace只观察到读取属性和写入标准输出。从报告包取出的设备号检查在Ubuntu的实际`/sys/power/resume`为`0:0`时，用sh和BusyBox都会拒绝继续。Android系统自己的配置还需单独确认。

## Android 17首次挂载前的入口

准备Android 17的两份源码副本。`ANDROID_CORE`指向[system/core](https://android.googlesource.com/platform/system/core/+/545d2487e38192a2ce25040897ced877cf6b4f53/init/first_stage_init.cpp)中包含`init/`的目录，`ANDROID_FS_MGR`指向[system/fs/fs_mgr](https://android.googlesource.com/platform/system/fs/fs_mgr/+/157112fcbaa00b6e84c63146cfde249c56cd652c/libdm/include/libdm/dm.h)中包含`libdm/`的目录。两条链接固定了测试所用的提交。

ARM64 Ubuntu还需安装支持C++20的G++或Clang++、dpkg-dev、strace、libselinux1-dev、android-libbase和相应的开发头文件。头文件不在默认位置时设置`ANDROID_HEADERS`，目录内应有`android-base/file.h`。

```sh
bash tests/test-guarded-init.sh "$ANDROID_CORE" "$ANDROID_FS_MGR"
CXX=clang++ bash tests/test-guarded-init.sh "$ANDROID_CORE" "$ANDROID_FS_MGR"
```

脚本把[补丁](../android/early/guarded-resume.patch)应用到`first_stage_init.cpp`与`first_stage_mount_android.cpp`的临时副本，用AOSP头文件检查[设备初始化调用](../src/piano_device.h)，再用libbase编译和链接[恢复入口](../src/piano_resume.h)的拒绝测试。在ARM64 Ubuntu上用G++和Clang++分别通过了普通用户进程的拒绝测试。strace未观察到电源接口、块设备、恢复目录和诊断标记的访问。测试未链接Android的libdm与完整init，也未以PID 1运行。尚未验证首次挂载、授权成功或镜像恢复。

[Android内核测试](kernel.md)单独检查保护选项开启、关闭时的对象和部分链接。[GKI测试](../../../kernel/android/gki.md)检查原厂依赖、控制器调用关系、BTF布局及完整内核产物。

## 内核读写隔离

`sudo bash tests/test-io-gate.sh`只在/run的tmpfs中创建96MiB回环卷。需要Ubuntu的gnudd、cryptsetup、dmsetup、util-linux、procps、udev和cmp。脚本不接收设备路径。临时LUKS2密钥仅用于检测口令成功或失败，底层加密卷已解锁。上层线性映射独立控制请求通行。没有挂载文件系统、激活交换区或进入休眠。

脚本暂停上层映射，发起直接读写并确认进程进入内核等待状态，检查底层样本没有改变。错误口令后分别检查两条路径。

- 在临时软件加密卷上改用error表，排队和新增的读写都应返回EIO。此操作可能导致已挂载文件系统出错，禁止用于实机/data。
- 保持原表暂停，再提交读写。四个请求必须保持等待，直到正确口令通过并恢复映射。随后逐项核对结果。

本机Android内核包含限制内联加密能力降级的诊断信息。[通用内核的映射表检查](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/drivers/md/dm-table.c)会拒绝削弱既有加密能力的新表。[linear](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/drivers/md/dm-linear.c)支持传递加密上下文，[error](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/drivers/md/dm-target.c)没有相同标志。因此Android设计保留原表，在授权失败时保持暂停。

实机要求受保护路径在生成休眠镜像前已停止新请求并排空在途请求，恢复后仍保持暂停。必须单独保证读取休眠镜像和授权不依赖受阻路径。仅在本次授权完成、存储密钥已更新且没有其他通路可绕开隔离时才允许恢复原表。用户空间解冻前必须处理授权失败，不能让系统带着无限等待的请求继续运行。实验只验证通过该映射的直接读写，未验证页缓存、丢弃请求、元数据、旁路访问、断电恢复或原厂内联加密。未在实机安装隔离层。

## 临时卷互斥与映射认证

在ARM64 Ubuntu运行`bash scripts/package.sh`构建后，使用`sudo bash tests/test-handoff.sh`可在/run的临时文件上测试。需要OpenSSL 3、jq、dmsetup、exfatprogs、util-linux及BusyBox。脚本为4KiB扇区回环设备生成当次实验的Ed25519密钥和映射描述，检查签名、启动标识、容量、范围、卷身份和版本，再建立只读dm-linear设备并读回全部内容。实验以进程内预期值检查版本，未接入硬件计数器。密钥仅用于本次测试。实验未读取真实Android文件地址，也不提供可用于实机的启动凭据。

未来的共享卷约定GPT名称为`piano_share`，只存放文档、下载和媒体。切换前须自行关闭应用并完整卸载。runtime/switch.sh识别到该卷时通过hold-share独占块设备，直到切换进程结束。测试覆盖挂载时拒绝切换、持有期间拒绝重新挂载以及释放后重新挂载。该约定仅适用于直接挂载的独立分区。不能把同一底层区域通过别名重新映射，也不能在休眠期间保留另一个系统的挂载。模块不会创建、自动挂载或自动卸载共享卷。Android内部卷挂载权限和UniXNU的文件系统支持仍需分别验证。
