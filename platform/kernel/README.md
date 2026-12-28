# 内核开发

## Ubuntu主线内核

[内核来源](../../kernel/source.json)锁定[linux-sm8750](https://github.com/yzddmr6/linux-sm8750)的`e87020348141086978e542fcd9661fbf4359e82a`，基于Linux 7.4-rc2。本机运行的发行版内核为`7.4.0-rc2-piano113`。内核源码在独立的工作目录，PianoCore保留版本、配置、构建工具和设备相关改动。

[发布构建入口](../../tools/build-kernel.sh)检查源码提交和工作区，按顺序合并`release_config_fragments`。从仓库根目录执行以下命令，`KERNEL_SOURCE`指向已按[构建指南](../../docs/BUILD.md)准备的干净源码树。

```sh
BUILD_MODULES=1 KERNEL_SOURCE="$KERNEL_SOURCE" OUT_DIR="$PWD/out/kernel-release" bash tools/build-kernel.sh
```

修改驱动、设备树或配置时，同时记录基于的内核提交、调用它的用户态程序、适用的屏幕与内存版本和实际验证范围。向上游贡献时，内核改动发往linux-sm8750，打包和用户态改动发往Ubuntu移植项目。发布ABI由上游维护者管理。

## Android原厂内核

[Android实验目录](android/)提供小米公开源码缺少的`hwid`接口和兼容性检查。[GKI实验](android/gki.md)从两槽启动内核和原厂模块核对UFS主机、QTEE依赖与结构布局。休眠保护补丁与[切换流程](../boot/switch/docs/kernel.md)一起维护。正常重启切换使用既有内核，不依赖这些补丁。
