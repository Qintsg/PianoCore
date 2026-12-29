# HyperOS电源菜单

在小米平板8 Pro的电源菜单中按住中央滑块，向左滑过提示再松开，确认重启到常规Ubuntu。向右滑只会说明保留应用的切换尚未开放。上下滑动交给小米原有监听器处理。锁屏、关机密码保护和触摸探索模式下保留原交互。

## 使用

1. 先在Ubuntu安装Cold 1.3，再用SukiSU Nova导入配套的`PianoSwitch-Cold-1.3.zip`。若管理器提示待重启生效，请等到下次正常启动Android后再切换。已有两端1.2的设备也能用横滑确认，等待时间沿用1.2的设置。
2. 安装`PianoPower-1.0.apk`，在支持Xposed API 82的LSPosed管理器中启用「PianoCore 电源菜单」，作用域只选「系统界面」即`com.android.systemui`。下次系统界面启动后加载。应用列表没有单独图标。
3. 保存工作，长按电源键。先左滑后回拉到中心再松手，菜单应保留。左滑至蓝色提示再松手会打开独立确认窗口，可以取消。只有点「重启到Ubuntu」才会向SukiSU申请本应用的Root权限。请勿给系统界面或小米插件单独授权。

只允许持有`android.permission.STATUS_BAR_SERVICE`的调用方打开确认窗口。界面进程不调用su。确认程序仅允许主用户执行已安装Cold的固定动作，命令与外部传入的数据无关。SukiSU模块负责机型、启动槽、待处理维护任务和引导菜单的检查。可以在LSPosed中关闭本扩展，在下一次加载系统界面时恢复原菜单。

若提示切换状态未确认，请在下次启动时手动选择Visor入口，并按[还原说明](../../docs/cold.md#实机检查)核对菜单。

## 构建和验证

在本目录执行`bash build.sh`，产物为`../../private/PianoPower-1.0.apk`。构建使用JDK 17、Android SDK平台23的公开编译接口、Ubuntu ARM64的aapt、zipalign、dx 1.16、apksigner 35.0.2，以及[官方Xposed API](https://api.xposed.info/)的82版编译依赖。清单要求Android 14及以上，目标API 37。只在小米平板8 Pro上启用。准备以下环境变量，路径使用绝对路径。

| 变量 | 内容 |
| --- | --- |
| `ANDROID_JAR` | 平台的android.jar |
| `ANDROID_BUILD_TOOLS` | 含aapt、zipalign、lib/dx.jar和apksigner.jar的目录 |
| `XPOSED_API` | api-82.jar，仅供编译 |
| `PIANO_APK_KEY`、`PIANO_APK_CERT` | 自有的PKCS#8 DER签名私钥和X.509证书。后续升级保留同一身份，材料放在仓库之外 |

已离线核对HyperOS 4.0.6.0.XPYCNXM的SystemUI 17.03.260226.r和系统界面插件18.3.2.57.0。插件在独立类加载器下创建`SliderView`，原厂`DragButton`监听器把取消和抬起都交给`handleActionUp`。扩展在方向明确前保留按下事件，纵向时交还原监听器，横向时不向它发送取消或抬起。

构建时运行四组尺寸的手势判定测试并验证APK签名和打包内容。原厂系统界面运行时的模块加载、手势显示、权限弹窗、竖向操作和实际重启需在Android中验证。
