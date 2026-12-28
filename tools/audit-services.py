# 项目 PianoSwitch
# 文件 audit-services.py
# 作者 Codex
# 日期 2026-12-28
# 离线检查原厂服务声明、休眠事件引用和内核映射限制，跳过软链接。

import argparse
import json
import os
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

PARTS = ("vendor", "odm", "system_ext")
MARKERS = (
    "vendor.car.hiber", "hiberExit", "secs2d", "swsusp", "hibernation_resume",
    "secure_hibernation", "hibernate_resume",
)


def inventory(root: Path, pattern: str) -> list[Path]:
    """收集普通文件。

    :param root: 已解出的镜像子目录。
    :param pattern: 文件匹配条件。
    :return: 本目录内的普通文件。
    """
    if not root.is_dir() or root.is_symlink():
        raise ValueError(root)
    return sorted(p for p in root.rglob(pattern) if not p.is_symlink() and p.is_file())


def references(files: list[Path], markers: tuple[str, ...]) -> list[str]:
    """用固定文本搜索检查文件中的可见标记。

    :param files: 普通文件。
    :param markers: 需要搜索的标记。
    :return: 包含至少一个标记的文件名。
    """
    flags = [item for marker in markers for item in ("-e", marker)]
    hits = []
    for start in range(0, len(files), 100):
        result = subprocess.run(
            ["grep", "-ailFZ", *flags, "--", *files[start:start + 100]],
            stdout=subprocess.PIPE, env={**os.environ, "LC_ALL": "C"},
        )
        if result.returncode not in (0, 1):
            result.check_returncode()
        hits.extend(os.fsdecode(p) for p in result.stdout.split(b"\0") if p)
    return hits


def main() -> None:
    """读取各分区副本并输出清单。

    :return: 标准输出中的JSON不包含二进制文件内容。
    """
    parser = argparse.ArgumentParser(description="核对QTEE服务与休眠事件")
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    if os.geteuid() == 0:
        raise PermissionError("请使用普通用户")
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
