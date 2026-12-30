# Android休眠如何保护数据卷

[早期解锁检查](qtee.md)还没有确认这台平板的量产固件能签发和消费跨启动授权。目前保持交替休眠关闭。[内核补丁](../kernel/)和[Android 17入口](../android/early/guarded-resume.patch)仅供离线构建。SukiSU包不安装内核、修改启动镜像或创建授权。

## 冷启动时先判断能否挂载

[Android 17的init](https://android.googlesource.com/platform/system/core/+/545d2487e38192a2ce25040897ced877cf6b4f53/init/first_stage_init.cpp)在首次挂载前处理恢复设备。[派生类的设备初始化](https://android.googlesource.com/platform/system/core/+/545d2487e38192a2ce25040897ced877cf6b4f53/init/first_stage_mount_android.cpp#93)已会挂载`/metadata`，所以补丁在它进入挂载分支前提交请求。[通用内核](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/kernel/power/hibernate.c)的`swsusp_check`会在`PM_RESTORE_PREPARE`之前检查休眠签名，[交换区代码](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/kernel/power/swap.c)可能写回卷头。等待通知回调再认证已经太晚。

`android-pm-guard.patch`启用`CONFIG_PIANO_SLEEP_GUARD`后，内核关闭自动恢复和用户空间快照设备。`/sys/power/resume`只允许读回设备号。专用入口`/sys/power/piano_resume`接受系统PID 1提交的块设备绝对路径。内核自行解析设备，不接受用户空间传来的授权结论。

1. 在系统休眠锁内核对零偏移、空恢复设备及本次启动的尝试次数。`get_lun`须从已验证的卷映射找到唯一UFS主机上的逻辑单元，用`scsi_device_get`持有引用。主机必须与本内核实际观察到的UFS调用一致。
2. `authenticate`先验证启动身份、映射、卷、镜像和单次使用条件。只有明确的`PIANO_IMAGE_EMPTY`允许本次启动继续。空卷不得附带恢复绑定。`PIANO_IMAGE_PENDING`须通过[两次启动身份检查](qtee.md#跨启动授权如何核对)才能进入内核恢复流程，成功时会回到原内核。状态未知、认证超时或恢复调用返回都按失败处理。
3. 失败时用`abort_restore`撤销本次尝试，不能将待恢复镜像改判为空卷。撤销必须幂等。已改写卷头时不能承诺可重试。撤销失败必须进入不可返回的`quarantine`。
4. 只有已认证空卷才会返回到[受保护的init入口](../src/piano_resume.h)复查设备号、LUKS标识及普通交换区签名。`/dev/.piano-resume`仅记录设备号供后续预检。任何软件标记都不能代替安全固件签发的授权。

实验内核只允许在初始化阶段用`piano_sleep_register`登记一份内建驱动的回调。内核复制这份表，初始化后只读，注册函数不向模块导出。没有驱动时不注册UFS监听，`hibernation_available()`返回假。含受保护入口的init在这种组合下无法完成启动，禁止刷入日常设备。

## 写入镜像和重新放行的条件

| 阶段 | 内核操作 | 可信驱动须提供的证据 |
| --- | --- | --- |
| 冻结用户进程前 | 只接受重启模式，拒绝电源测试模式。`select_data`定位隔离层，`prepare`准备本轮事务，返回源启动代号和持有引用的授权设备 | 控制器直接依赖该设备，驱动注册了专用恢复回调。受保护请求都经过隔离层，镜像、授权服务和看门狗可独立访问 |
| 冻结线程后、设备冻结前 | `dm_piano_pause`阻止新请求，`validate`复查事务 | 不等待Binder、vold或已暂停的卷 |
| 设备冻结后、建立快照前 | `piano_check_frozen`复查授权设备的绑定、恢复回调和冻结状态，再检查主机重置条件。发生唤醒或验证失败时取消本次休眠 | 内建主机要确认链路关闭且主机和设备逻辑单元均未进入运行时暂停。原厂主机必须提供`vendor_link_off`，只检查冻结状态，不访问设备 |
| 原内核重新启用设备后、写入镜像前 | 在`PMSG_THAW`路径核对`failed_resume`、`failed_resume_early`和`failed_resume_noirq` | 任一计数增加都取消本次写入，撤销时须确认原存储会话仍然可用 |
| 镜像写完后 | `seal`提交认证信息，保持数据卷暂停 | 仅接受完整落盘的镜像，绑定本机、启动版本、卷身份、镜像内容和防重放计数 |
| 恢复镜像返回后 | 在`syscore_resume`前把保护状态设为`PIANO_UFS_LOCKED`。设备中断恢复且早期回调完成后，允许授权设备在自己的`restore`回调中发起一次请求 | [厂商授权驱动](qtee.md#恢复内核如何等待安全服务)须独立确认通信就绪，验证镜像卷、数据卷和主机，重新取得本次启动有效的授权 |
| 控制器重新启用时 | 仅在授权后允许受限钩子执行`piano_reprogram_slots`。提前触发或重复调用都不能放行 | 使用本次有效的封装逐个更新并确认硬件槽，不在UFS回调里申请授权 |
| 设备恢复结束、解冻进程前 | 核对设备恢复错误、三类失败计数、主机与回调状态，再执行`refresh` | 独立确认控制器、元数据加密、所有文件密钥对象及硬件槽都可用，消费票据后才允许`dm_piano_release` |
| 原内核放弃休眠 | `cancel`撤销本轮事务，包括准备阶段只完成了一部分的情况 | 撤销和放行均需成功。无法撤销、提交失败或恢复验证失败时保持隔离并进入`quarantine` |

新启动内核写入普通内存的状态会被恢复镜像覆盖。两个内核必须分别向同一个可信服务证明身份。主机指针只在所属内核内比较。授权和状态核对需覆盖断电、重放、OTA换槽、用户身份变化和镜像被替换，可靠计数与密钥都不能放进EFI变量、启动参数、普通文件或恢复镜像。

## 何时可以提交镜像

[内核的交换区写入路径](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/kernel/power/swap.c#497)分开写入正文、映射表和卷头。实验保护要求完成所有批量请求，同步写完最后一页映射表，再读取并检查交换区签名。前面任何一步失败，都不能发布休眠卷头或调用`seal`。

[6.6.118的Device Mapper](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/drivers/md/dm.c#962)会拆开带数据的预刷新。预刷新完成时，即使收到错误，它也可能将数据部分重新入队。写入和重置卷头都先用[blkdev_issue_flush](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/block/blk-flush.c#477)单独刷新缓存。刷新失败时不提交卷头。成功后再以[REQ_FUA](https://docs.kernel.org/block/writeback_cache_control.html)写入，等待数据持久化。

写入休眠标记时若设备返回错误，卷头可能已经改变。此时直接进入`quarantine`，保持原交换区页和数据卷隔离。恢复请求通过认证后，内核以读写方式打开镜像设备。设备只读、设置块大小失败、原交换区签名或硬件标识不符时，禁止重置卷头。重置失败时撤销本次恢复授权，不能继续挂载。读取压缩镜像时，即使后续请求提交失败，也要等在途预读结束再释放缓冲区。

这些条件仍需在实际映射和控制器上验证。设备报告的持久化结果、硬件掉电行为和可信端镜像认证各自需要独立证据。

## 如何区分同一次开机的多份快照

同一次启动可能取消休眠后重试。两次准备使用相同的源启动代号，内核还要核对[可信端登记的快照编号](qtee.md#跨启动授权如何核对)。编号是公开的UUID，不含密钥或授权凭据。可信端必须认证完整镜像、阻止镜像在读取期间被替换，并拒绝重放。

- 写入时，内核把编号附加到[`swsusp_info`](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/kernel/power/power.h#10)的原有字段之后，编译时要求结构仍占一页。原版[初始化函数](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/kernel/power/snapshot.c#2189)会清零整页，缺少编号的旧镜像无法通过检查。
- 冷启动内核在读取卷头前向可信端取得绑定。`swsusp_check`检查交换区标记，`swsusp_read`读入镜像首页，在使用页数和进入压缩或普通读取分支前核对编号。编号不符或读入失败时保留休眠标记。完整读入成功后才重置交换区签名。签名写回失败时禁止进入恢复内核。
- 恢复内核用快照内存中的编号独立核对可信端返回的绑定。失败时保持隔离。冷启动内核的普通变量不能作为跨启动证明，尤其不能依赖[`__nosavedata`在ARM64地址随机化下保留的值](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/arch/arm64/kernel/hibernate.c#37)。

## 为什么要区分两套UFS核心

[6.6内核的UFS恢复](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/drivers/ufs/core/ufshcd.c)包含主机和设备逻辑单元两条路径。A、B槽的[模块检查](../tools/audit-ufs-hook.py)确认原厂`ufs_qcom`有自己的主机模板和UFS核心。普通Hibern8唤醒成功可以跳过主机重置，链路关闭的分支才进入`ufshcd_reset_and_restore`。只在通用内核的`ufshcd_hba_enable`前后增加检查，无法约束原厂模块里的同名函数。

`android-ufs-guard.patch`使用SCSI主机模板区分归属。对原厂主机只比较标准SCSI接口提供的私有区地址，内部字段由匹配版本的厂商驱动解释。实际分配尺寸和成员偏移见[布局检查](../../../kernel/android/gki.md)。内建主机还要核对硬件封装能力、槽位及控制器启用结果。

[受限钩子](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/include/trace/hooks/ufshcd.h)在[这份内核](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/kernel/tracepoint.c)中允许第二个监听者。保护路径只接受本驱动独占监听。普通启动仅观察主机，保留原厂返回值。恢复时检查主机、调用顺序、监听者和原始状态`-EOPNOTSUPP`。重复、并发、缺失或不明来源的回调都不能完成恢复。

原厂回调返回其他错误也可能继续启用控制器。故障必须在回调内转入不可返回的隔离处理，不能只设置错误码。内建核心会继续检查控制器初始化的前后通知和最终状态。对原厂核心，收到回调只证明执行过这一步，仍须由`refresh`独立核对硬件结果。

## 恢复时如何检查密钥槽

[Android通用内核的批量重编程函数](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/block/blk-crypto-profile.c#420)遇到错误会告警，调用者拿不到每个槽的结果。[小米公开驱动](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/45fb9bd6ae5ba2942fc1d53e4b6b46ef76992f71/drivers/ufs/host/ufshcd-crypto-qti.c#L70-L87)在控制器重置期间会拒绝写槽，其他时候返回ICE的编程结果。量产模块实际允许写槽的时间仍需厂商确认。

1. 从逻辑单元的请求队列取得加密配置，核对控制器、硬件封装能力和写槽回调。厂商驱动须保证整个事务期间设备绑定和配置有效，且只有一个使用硬件封装密钥的控制器。
2. 恢复回调尝试取得配置写锁。锁被占用、槽仍有请求引用、封装类型不符或任何驻留对象未获本次授权时，整批停止。检查全部通过才逐槽调用驱动的`keyslot_program`。第一次失败就释放锁并进入隔离，禁止带着部分写入的结果恢复读写。
3. 即使所有槽都空闲，`refresh`仍须核实控制器和全部存活的密钥对象。恢复后的取槽快慢路径都在锁内核对`resolve_key`提供的对象，覆盖缓存命中、等待空槽后重试和首次装入。验证失败时请求返回I/O错误。如果覆盖槽位失败，或后续控制器重置时验证或编程失败，内核先在写锁内标记`PIANO_UFS_FAILED`，再解锁并进入隔离。等待锁的请求无法继续命中缓存。
4. 驱动必须保证受限钩子在整个生命周期内独占，禁止并发注册。首次恢复后的取槽和后续重置仍会检查监听者。检测到其他回调时拒绝取槽，重置时进入隔离。

## 隔离层与等待

只允许专用的单段、按bio提交的linear设备。设备号不同仍可能共用底层路径，厂商驱动必须验证整条映射。原厂`/data`映射不能直接当作隔离层。

暂停与放行使用`mutex_trylock`。锁冲突、内部暂停、未完成请求和繁忙工作项都会阻止快照。SRCU同步与冻结内核线程共用[内核冻结时限](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/kernel/power/process.c#28)，按`try_to_freeze_tasks`的退避间隔检查进度。一旦开始阻止新请求，遇到超时、唤醒或排队请求都要保持暂停。唤醒检查位于暂停调用前后。只有可信驱动确认撤销成功且原存储会话仍有效，原内核才能恢复读写。保护期间拒绝普通`dm_resume`和`dm_swap_table`。

[dm_wq_work](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/drivers/md/dm.c#2609)在映射暂停时直接退出。即便工作项空闲，`deferred`里也可能有请求。[块设备请求持有密钥引用](qtee.md#恢复后第一次读写会用到哪些密钥)。因此内核在暂停后、关闭其他CPU和中断后、写入镜像前、恢复授权前和放行前检查未完成请求、延迟队列与重新排队的请求。读取两个队列时尝试取得`deferred_lock`，有冲突就停止。恢复放行时在同一把锁内复查队列并解除暂停。原内核撤销事务后可以用原会话继续排队的请求。

提交线程可能在检查暂停标志前被抢占，也可能在确认暂停后等不到队列锁。内核在提交入口记录本设备的恢复次数，取得映射后再与暂停标志一起读取。需要排队时，在队列锁内再核对一次。跨过恢复放行时刻的旧请求返回I/O错误。已在处理的带数据刷新请求要先将数据部分入队，才能减少在途请求数。

两套64位源码的[映射设备标志](https://android.googlesource.com/kernel/common/+/68323fb3917dc7f98c929075e8833fb9c2e605b5/drivers/md/dm-core.h#150)使用第0至10位。实验补丁用第11位标记隔离，高32位记录该设备的恢复次数。放行时在队列锁内用一次原子操作递增计数并解除暂停。标志发生并发变化或计数即将溢出时保持隔离。原内核取消休眠时计数不变。该计数只在当前内核同步请求，可信服务另行负责防重放。更新源码时须重新确认标志位的用途。

冻结时限只覆盖冻结线程与等待SRCU的阶段。它无法限制驱动自己的I/O或识别还没提交到隔离层的请求。原厂配置没有启用`DPM_WATCHDOG`。厂商驱动仍须证明看门狗、授权服务和故障处理路径都不依赖暂停卷，并验证并发、异常掉电和设备恢复失败时的行为。

## 复现离线检查

按[小米内核构建记录](../../../kernel/android/README.md)或[通用内核构建记录](../../../kernel/android/gki.md)准备源码，依次应用两个补丁。从`platform/boot/switch`运行`bash tests/test-pm-build.sh "$KERNEL_SRC" "$PIANO_CONFIG"`。用实际启动配置分别开启和关闭保护，编译休眠、交换区、设备电源管理、Device Mapper、SCSI、块加密、UFS和Android钩子，部分链接并检查符号和ARM64调用位置。在ARM64主机上，脚本还会用同一份内核头文件和`lib/uuid.o`运行[test-binding.c](../tests/test-binding.c)，检查空记录、启动身份、缺失编号和不同快照。编译与模块布局检查无法验证可信服务、控制器时序或设备实际恢复。
