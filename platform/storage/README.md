# 存储与离线检查

分区调整已暂停。本机Ubuntu根分区为256GiB。正常切换使用现有EFI菜单，不用安装存储模块。

| 目录 | 保存的工作 | 写入范围 |
| --- | --- | --- |
| [offline-report](offline-report/) | 在Android读取内核、早期维护入口、F2FS容量和未挂载的Ubuntu状态 | 运行模块会把报告写入Android的rescue目录 |
| [resize-192](resize-192/) | 192GiB布局演练、F2FS容量预检和存储准备模块 | 构建只写本地文件。安装准备模块会在Android登记早期任务并写入维护工具 |

在本目录用普通用户运行`bash offline-report/build-android.sh`可生成`offline-report/private/Piano-Sleep-Check-v1.1.zip`。需要Bash、zip和BusyBox。报告模块依赖[预检脚本](resize-192/module/checks.sh)与已就绪的Android存储工具。

2026-12-28的Android 17报告确认唯一维护入口已经执行、F2FS元数据能覆盖目标容量。Ubuntu文件系统当时通过离线只读检查。原始报告、分区表、恢复镜像及设备标识只留在本机。
