# 项目 PianoSwitch
# 文件 audit-services.py
# 作者 Codex
# 日期 2026-12-28
# 离线检查原厂服务声明、休眠事件引用和内核映射限制，跳过软链接。

import argparse
import json
import os
import stat
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import NoReturn

PARTS = ("vendor", "odm", "system_ext")
MARKERS = (
    "vendor.car.hiber", "hiberExit", "secs2d", "swsusp", "hibernation_resume",
    "secure_hibernation", "hibernate_resume",
)
RESUME_DEVICE = "androidboot.hibernation_resume_device"
STARTUP_MARKERS = MARKERS + (
    RESUME_DEVICE, "/sys/power/resume", "/sys/power/piano_resume",
    "hiberEntry", "hiberEnter", "QTEEConnector", "qcom_scm_hibernate_exit",
    "fs_mgr_is_hybrid_supported", "/metadata/hybrid_enable",
    "/sys/fs/f2fs/features/hybrid", "/ufshybrid/",
)


def stop_walk(error: OSError) -> NoReturn:
    """阻止把扫描不完整的目录当作未找到标记。

    :param error: 操作系统返回的遍历错误。
    :raises OSError: 直接交给调用者处理。
    """
    raise error


def inventory(root: Path, pattern: str) -> list[Path]:
    """收集普通文件。

    :param root: 已解出的镜像子目录。
    :param pattern: 文件匹配条件。
    :return: 本目录内的普通文件。
    """
    if not root.is_dir() or root.is_symlink():
        raise ValueError(root)
    files = []
    for folder, _, names in os.walk(root, onerror=stop_walk, followlinks=False):
        for name in names:
            path = Path(folder) / name
            if path.match(pattern) and stat.S_ISREG(path.lstat().st_mode):
                files.append(path)
    return sorted(files)


def references(files: list[Path], markers: tuple[str, ...], *, match_case: bool = False) -> list[str]:
    """用固定文本搜索检查文件中的可见标记。

    :param files: 普通文件。
    :param markers: 需要搜索的标记。
    :param match_case: 启动参数名与运行时检查采用相同的大小写。
    :return: 包含至少一个标记的文件名。
    """
    flags = [item for marker in markers for item in ("-e", marker)]
    hits = []
    for start in range(0, len(files), 100):
        result = subprocess.run(
            ["grep", "-alFZ" if match_case else "-ailFZ", *flags, "--", *files[start:start + 100]],
            stdout=subprocess.PIPE, env={**os.environ, "LC_ALL": "C"},
        )
        if result.returncode not in (0, 1):
            result.check_returncode()
        hits.extend(os.fsdecode(p) for p in result.stdout.split(b"\0") if p)
    return hits


def startup_report(root: Path, init: Path, bootconfig: Path) -> dict[str, object]:
    """分开列出第一阶段程序、静态启动配置与系统文件中的标记。

    :param root: 已解出的system镜像根目录，包含system/bin。
    :param init: 从init_boot解出的第一阶段init程序。
    :param bootconfig: 从同一版本vendor_boot解出的bootconfig。
    :return: 启动文件只报告标记是否出现，系统分区仅报告相对路径。
    """
    for name, path, kinds in (
        ("init", init, ("application/x-executable", "application/x-pie-executable")),
        ("bootconfig", bootconfig, ("text/plain",)),
    ):
        if path.is_symlink() or not path.is_file() or not path.stat().st_size:
            raise ValueError(f"缺少普通文件 {name}")
        mime = subprocess.check_output(["file", "-b", "--mime-type", "--", path], text=True)
        if mime.strip() not in kinds:
            raise ValueError(f"请传入已经解出的{name}")
    files = inventory(root, "*")
    for name in ("system/bin/init", "system/bin/vold", "system/etc/init/hw/init.rc",
                 "system/lib64/libfs_mgr.so"):
        if root / name not in files:
            raise ValueError(f"缺少系统镜像文件 {name}")
    if init.samefile(root / "system/bin/init"):
        raise ValueError("需要init_boot的第一阶段程序")

    # 先一次筛出相关文件，避免按每个标记反复扫描整个system镜像。
    candidates = [Path(name) for name in references(files, STARTUP_MARKERS)]
    return {
        "init_boot_markers": {
            key: bool(references([init], (key,)))
            for key in STARTUP_MARKERS + ("KeyMint", "qsee", "qtee")
        },
        "vendor_boot_markers": {
            RESUME_DEVICE: bool(references([bootconfig], (RESUME_DEVICE,), match_case=True)),
        },
        "system_files": len(files),
        "system_rc": sum(path.suffix == ".rc" for path in files),
        "system_refs": {
            key: [str(Path(name).relative_to(root)) for name in references(candidates, (key,))]
            for key in STARTUP_MARKERS
        },
    }


def main() -> None:
    """读取各分区副本并输出清单。

    :return: 标准输出中的JSON不包含二进制文件内容。
    """
    parser = argparse.ArgumentParser(description="核对QTEE服务与休眠事件")
    parser.add_argument("directory", type=Path)
    parser.add_argument("--early-boot", type=Path, nargs=2, metavar=("INIT", "BOOTCONFIG"),
                        help="检查早期启动，位置参数改为解出的system镜像根目录")
    args = parser.parse_args()
    if os.geteuid() == 0:
        raise PermissionError("请使用普通用户")
    if args.early_boot:
        print(json.dumps(startup_report(args.directory, *args.early_boot), indent=2))
        return
    os.chdir(args.directory)
    report = {}
    for part in PARTS:
        config = Path(part)
        manifests = inventory(config / "vintf", "*.xml")
        services = set()
        for file in manifests:
            tree = ET.parse(file)
            if tree.getroot().tag != "manifest":
                continue
            for name in tree.findall(".//hal/name"):
                if name.text and any(token in name.text.lower() for token in
                                     ("qtee", "qsee", "keymint", "hiber", "escrow", "s2d")):
                    services.add(name.text)
        scripts = inventory(config, "*.rc")
        programs = inventory(Path(part + "-bin"), "*")
        libraries = inventory(Path(part + "-libs"), "*")
        report[part] = {
            "vintf_xml": len(manifests), "matching_services": sorted(services),
            "rc": len(scripts), "executables_and_files": len(programs),
            "libraries_and_files": len(libraries),
            "rc_refs": references(scripts, MARKERS),
            "binary_refs": references(programs + libraries, MARKERS),
            "connector_libraries": references(libraries, ("qteeconnector",)),
        }
    kernel = Path("boot/kernel")
    if not kernel.is_file() or kernel.is_symlink():
        raise ValueError(kernel)
    report["kernel_markers"] = {marker: bool(references([kernel], (marker,)))
                                for marker in ("dm_suspend", "dm_resume", "dm_swap_table",
                                               "io_err_map", "linear_map",
                                               "Inline encryption capabilities of new DM table")}
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
