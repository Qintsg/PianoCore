# PianoCore

Kernel, hardware, boot and virtualization work for the **Xiaomi Pad 8 Pro** (`piano`, Snapdragon 8 Elite SM8750).

[简体中文](README.md) · [Development history](platform/docs/implementation.md) · [Platform guide](platform/) · [Ubuntu guide](docs/UBUNTU.en.md) · [System switching](platform/boot/switch/docs/cold.md)

PianoCore is a fork of [yzddmr6's Ubuntu port](https://github.com/yzddmr6/xiaomipad-8pro-mainline). Distribution tools and device packages keep their upstream paths. [platform/](platform/) groups the additional work by component so different operating systems can share the boot code, hardware notes and firmware. Most platform notes are in Chinese.

## Where to start

| Goal | Resources |
| --- | --- |
| Install Ubuntu 26.04 LTS | [Upstream guide](docs/UBUNTU.en.md) · [Installation](docs/INSTALL.en.md) · [Recovery](docs/FLASHING.en.md) |
| Switch systems with the existing Visor menu | [Ubuntu power menu](platform/boot/switch/docs/cold.md#gnome电源菜单) · [HyperOS power menu](platform/boot/switch/android/power-menu/) · [Boot flow](platform/boot/) |
| Build a kernel or bring up hardware | [Kernel sources and builds](platform/kernel/) · [Android kernel](platform/kernel/android/) · [Input](platform/devices/input/) · [Fingerprint](platform/devices/fingerprint/) |
| Work on Gunyah | [EFI handoff](platform/virtualization/gunyah/) · [Guest firmware](platform/virtualization/edk2/) · [GunyahVM](docs/VIRTUALIZATION.md) |
| Check previous experiments | [Device and offline results](platform/docs/implementation.md) · [Hibernation](platform/boot/switch/docs/kernel.md) · [Storage](platform/storage/) |

## ⚠️ Read Before Installing

The initial Ubuntu installation wipes Android data. Read the [upstream precautions](docs/UBUNTU.en.md#️-read-before-installing), prepare independent backups that you can restore and identify the current boot layout. Get system images from [upstream releases](https://github.com/yzddmr6/xiaomipad-8pro-mainline/releases).

**If Visor already lists HyperOS and Ubuntu**, check the [supported layout](platform/boot/switch/docs/cold.md) before switching. The upstream switcher writes boot images. PianoSwitch uses the existing menu for a normal reboot. Save your work first, as this closes all applications. Install Cold 1.3.1 on Ubuntu before importing the matching Android module. Visor allows two seconds to change the selection when switching from Android to the standard Ubuntu entry and back in that Ubuntu session. The [isolated Visor test](platform/boot/switch/docs/cold.md#隔离验证visor选择) confirmed the named entries and both countdowns. The virtual machine stopped at the device tree check for Ubuntu and an exception after the HyperOS splash. An automatic round trip on hardware remains unverified.

The optional HyperOS power menu extension requires LSPosed. Install `PianoPower-1.0.1.apk` normally and enable it only for System UI (`com.android.systemui`). Once System UI has reloaded, unlock the tablet, hold the power key, swipe left from the slider and confirm. Only the confirmation app needs root access for this action. Right swipe indicates that session preservation is unavailable. The plugin has been checked offline against HyperOS 4.0.6.0.XPYCNXM. On-device interaction remains unverified.

<a id="support-matrix"></a>

## Hardware Support

The [upstream support matrix](docs/UBUNTU.en.md#hardware-support) covers the distribution. These results come from one tablet with a BOE display as of 2026-12-28.

| Area | Verified | Open |
| --- | --- | --- |
| Ubuntu and HyperOS | Both boot by manual selection. HyperOS is the default. Ubuntu preflight passed and both restore paths worked on an EFI copy. | Android module installation and an automatic round trip |
| Gunyah | Ubuntu receives resource manager data and the driver has created a device node. | A 9216MiB guest returned `0x9` at `MEM_ACCEPT` |
| Pen, keyboard and touchpad | The Focus Pen Pro registers and tracks movement. Keyboard and touchpad input work. | Some clicks in Codex and keyboard authentication on reconnect |
| Side fingerprint reader | Android driver objects linked in a partial build. | Ubuntu has yet to enumerate the reader |
| Preserving applications | Tested temporary encrypted volumes and offline mappings. [Linked an Android kernel and checked UFS interfaces for both slots](platform/kernel/android/gki.md). | Cross-boot QTEE authorization, Xiaomi storage configuration and device resume on both systems |

Hibernation experiments are disabled by default. Partition resizing is on hold. [Normal reboot switching](platform/boot/switch/docs/cold.md) uses the existing partitions and kernels.

## Development and testing

Install the dependencies in the [platform guide](platform/) and run this from the repository root. The checks use local sources and temporary files and require no administrator privileges.

```sh
make -C platform check
```

See the [build guide](docs/BUILD.en.md) for a full Ubuntu build. Include the model, kernel version and reproduction steps in reports. Remove device identifiers, pairing data, personal paths and sensitive log entries before posting.

## Acknowledgments and Licensing

Thanks to the [upstream Ubuntu port](https://github.com/yzddmr6/xiaomipad-8pro-mainline), [linux-sm8750](https://github.com/yzddmr6/linux-sm8750) and [the original contributors](docs/UBUNTU.en.md#acknowledgments-and-licensing). Original PianoCore integration code uses the [MIT license](LICENSE). Kernel patches and third-party components retain their own licenses. See [NOTICE](NOTICE) and the [firmware policy](firmware/README.md#distribution-policy) for sources and exceptions.
