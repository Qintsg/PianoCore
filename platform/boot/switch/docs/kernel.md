# Android内核与跨启动授权

从`platform/boot/switch`目录执行文中的构建命令。相关工具和固件检查见[早期解锁与原厂授权](qtee.md)。

## 小米公开源码与A槽模块

小米为平板8 Pro公开了[piano-w-oss](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/tree/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71)。[qseecom_proxy.c](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/misc/qseecom_proxy.c)把请求交给注册的驱动。A槽vendor ramdisk内，smcinvoke_dlkm.ko引用provide_qseecom_kernel_fun_ops，qseecom_proxy.ko导出该符号。公开的[QTEE通信说明](https://docs.kernel.org/next/tee/qtee.html)介绍对象和调用方式。尚未确认休眠可信应用的接口定义、授权策略或跨启动生命周期。

需要小米或高通提供与当前固件匹配的服务标识、公开客户端头文件、调用版本和错误语义，以及以下保证。

- 哪些受信任的启动阶段能在不挂载/data和/metadata、不依赖普通用户进程时使用该服务。
- 如何让安全固件对镜像完成、身份、单次使用、取消和断电作出可验证的判断。不得把上一轮启动的临时封装或内存标志作为本轮授权。
- 如何在恢复内核首次放行前确认所有活跃存储密钥都已重新授权，以及哪些失败必须由独立于数据卷的故障处理程序接管。

### Android内核休眠隔离补丁

`kernel/android-pm-guard.patch`与`kernel/android-ufs-guard.patch`按GPL-2.0-only提供，仅供内核开发。基于[Android 6.6休眠流程](https://android.googlesource.com/kernel/common/+/refs/heads/android15-6.6/kernel/power/hibernate.c)。目前没有可信固件驱动实现，打开CONFIG_PIANO_SLEEP_GUARD会关闭设备的休眠能力。此补丁没有加入SukiSU安装包。不要将实验内核刷入设备。

启用时要求Device Mapper内建，禁用用户空间快照设备和内核自动恢复。仅接受显式设备、零偏移和重启模式。厂商驱动须在内核初始化期间注册长期有效的只读piano_sleep_ops。注册入口不导出给模块。未注册时hibernation_available返回假。授权过程不接受用户空间写入的成功标志。

| 时机 | 内核动作 | 厂商驱动需要保证的条件 |
| --- | --- | --- |
| 冻结用户进程前 | select_data定位隔离层，prepare完成需要用户空间参与的准备 | 保证镜像与隔离层无循环依赖，事先准备独立看门狗。准备失败须自行清理 |
| 冻结可冻结线程后、dpm_prepare前 | dm_piano_pause检查专用linear层并阻止请求，validate复核事务 | 只检查已准备的状态，不等待Binder、vold、普通文件系统或受保护设备 |
| 写完镜像后 | seal提交本次镜像的认证信息，保持数据卷暂停 | 授权绑定本机、启动版本、卷身份、镜像内容和防重放计数。只接受完整落盘的镜像 |
| 新启动内核收到恢复请求时 | authenticate先于swsusp_check，错误向sysfs调用者返回 | 在首次挂载前验证镜像，防止检查后内容被替换。引导端必须在失败时停止后续挂载 |
| 恢复内核重启UFS控制器前 | `authorize_ufs`检查本次授权，调用`android_rvh_ufs_reprogram_all_keys` | 回调必须明确返回成功，旧会话的封装不能用于本次启动 |
| 恢复内核完成设备恢复、解冻进程前 | 检查恢复错误及三类设备恢复失败计数，调用refresh，成功才dm_piano_release | 从可信端核对本次启动并消费授权，更新元数据、文件加密对象及硬件槽，不能信任镜像中的旧授权 |
| 原内核取消休眠 | cancel撤销未完成事务后恢复原表 | 只允许原会话回退。无法撤销、提交失败或恢复失败时，quarantine必须保持隔离并转入不可返回的故障处理 |

跨启动的授权状态必须由安全固件管理。新内核中普通内存里的验证结果会被休眠镜像覆盖。KeyMint的[earlyBootEnded](https://android.googlesource.com/platform/hardware/interfaces/+/refs/heads/main/security/keymint/aidl/android/hardware/security/keymint/IKeyMintDevice.aidl)限制早期密钥使用时段。[Resume-on-Reboot](https://source.android.com/docs/core/ota/resume-on-reboot)用于更新重启后的用户数据解锁。两者均未提供本项目需要的镜像授权和恢复内核密钥更新协议。仍需厂商提供支持此流程的可信应用和调用规范。

## 等待和失败处理

隔离层只接受单段、按bio提交的linear映射。数据卷与镜像设备编号不同仍可能共用底层路径，厂商驱动必须核实完整拓扑。原厂/data映射不能直接替代隔离层。

暂停与放行使用mutex_trylock。锁冲突、内部暂停、未完成请求或繁忙工作项会拒绝本次暂停。SRCU同步的轮询期限为1秒，超时撤销阻塞。该期限仅限轮询，不保证整个休眠流程在1秒内返回。保护期间拒绝普通dm_resume和dm_swap_table。冻结后的验证、提交和密钥刷新限制内存回收发起的I/O。该限制无法阻止驱动主动读写。

若设备恢复回调同步读取暂停卷，线程仍可能等待。原厂配置未开启DPM_WATCHDOG。测试前需要厂商确认可独立运行的看门狗、故障隔离路径及授权超时语义。目前没有可供实机使用的驱动，未验证内核恢复回调、页缓存和硬件密钥更新。

## 恢复内核的UFS状态

恢复镜像返回后，在`syscore_resume`前将控制器状态置为等待。只有第一次受保护的初始化能进入授权流程。授权、受限钩子和主机控制器初始化全部完成后，状态才能进入就绪。漏报、重复、并发和错误返回都会阻止放行。完成设备恢复后再调用`refresh`核对本次授权，成功后才能释放暂停的映射。

原厂钩子只返回重编程状态，不能单独证明可信固件已经重新授权。实验路径要求内建驱动提供`authorize_ufs`并在`refresh`时复核。缺少这套接口时保持休眠不可用。普通启动继续使用内核原有初始化逻辑。

## 离线验证

参照[小米内核构建记录](../../../kernel/android/README.md)准备源码副本，按顺序应用两个补丁。`tests/test-pm-build.sh`分别关闭和开启保护选项，使用本机A槽内核配置编译休眠、快照、交换区、设备电源管理、Device Mapper和UFS对象，检查部分链接及缺少授权驱动时的条件分支。

小米6.6.57源码的两组对象编译及部分链接已通过。较早的[Android 6.6.111通用内核](https://github.com/aosp-mirror/kernel_common/tree/e148935a1d484f8a9a0742acbb22ca966f8067df)测试仅覆盖第一份休眠隔离补丁。当前仍有一个UFS导出符号版本与原厂不同。尚未完成完整内核链接、设备驱动恢复时序或实机休眠恢复验证。
