# /// script
# requires-python = ">=3.11"
# dependencies = ["pyelftools==0.33"]
# ///
# 项目 PianoSwitch
# 文件 audit-ice.py
# 作者 Codex
# 日期 2026-12-28
# 离线检查原厂服务依赖和UFS密钥恢复相关模块，不运行镜像中的程序。

import argparse
import json
import xml.etree.ElementTree as ET
from pathlib import Path

from elftools.elf.elffile import ELFFile

HOOK = "__tracepoint_android_rvh_ufs_reprogram_all_keys"
SYMBOLS = {
    HOOK, "blk_crypto_reprogram_all_keys", "qcom_ice_program_key_hwkm",
    "qcom_scm_config_set_ice_key", "qcom_ice_resume",
}


def inspect_service(root: Path, entry: str) -> dict:
    """枚举单个程序或库在vendor内的动态依赖。

    :param root: 解出的vendor目录。
    :param entry: 相对于vendor的入口。
    :return: 已找到的文件和需要从其他镜像提供的依赖。
    """
    pending = [entry]
    found: set[str] = set()
    external: set[str] = set()
    while pending:
        name = pending.pop()
        if name in found or name in external:
            continue
        path = (root / name).resolve()
        if not path.is_relative_to(root):
            raise ValueError(f"依赖越过vendor目录 {name}")
        if not path.is_file():
            if name == entry:
                raise FileNotFoundError(name)
            external.add(name)
            continue
        with path.open("rb") as stream:
            elf = ELFFile(stream)
            if elf["e_machine"] != "EM_AARCH64":
                raise ValueError(name)
            for segment in elf.iter_segments():
                if segment["p_type"] == "PT_INTERP":
                    external.add(segment.get_interp_name())
                if segment["p_type"] == "PT_DYNAMIC":
                    for tag in segment.iter_tags("DT_NEEDED"):
                        if Path(tag.needed).name != tag.needed:
                            raise ValueError(tag.needed)
                        pending.append("lib64/" + tag.needed)
        found.add(name)
    return {"vendor": sorted(found), "external": sorted(external)}


def inspect_modules(root: Path) -> dict:
    """读取模块的未定义符号，区分UFS调用方和其他引用方。

    :param root: 已解出的模块目录。
    :return: 模块计数及相关导入符号。
    """
    modules = sorted(root.rglob("*.ko"))
    if not modules or any(root.rglob("*.ko.*")):
        raise ValueError(f"需要解压后的内核模块 {root}")
    refs: dict[str, list[str]] = {}
    for module in modules:
        if not module.resolve().is_relative_to(root):
            raise ValueError(module)
        with module.open("rb") as stream:
            table = ELFFile(stream).get_section_by_name(".symtab")
            if table is None:
                raise ValueError(f"缺少符号表 {module.name}")
            hits = sorted(s.name for s in table.iter_symbols()
                          if s["st_shndx"] == "SHN_UNDEF" and s.name in SYMBOLS)
            if hits:
                refs[str(module.relative_to(root))] = hits
    return {"count": len(modules), "imports": refs}


def inspect_keymint(vendor: Path) -> dict:
    """从原厂声明和动态符号读取接口与安全存储路径。

    :param vendor: 可信的vendor镜像解包目录。
    :return: 接口声明、导出方法和监听器配置。
    """
    manifest = ET.parse(vendor / "etc/vintf/manifest/"
                        "android.hardware.security.keymint-service-qti.xml")
    hal = manifest.find("./hal[fqname='IKeyMintDevice/default']")
    if hal is None or hal.findtext("name") != "android.hardware.security.keymint":
        raise ValueError("未找到默认KeyMint设备")
    paths = ET.parse(vendor / "etc/gpfspath_oem_config.xml")
    with (vendor / "lib64/libqtikeymint.so").open("rb") as stream:
        symbols = ELFFile(stream).get_section_by_name(".dynsym")
        methods = ("convertStorageKeyToEphemeral", "earlyBootEnded")
        exports = {name: False for name in methods}
        for symbol in symbols.iter_symbols():
            if symbol["st_shndx"] == "SHN_UNDEF":
                continue
            for name in methods:
                if name in symbol.name and "AndroidKeyMintDevice" in symbol.name:
                    exports[name] = True
    return {
        "version": hal.findtext("version"),
        "exports": exports,
        "listener_paths": [node.text.strip() for node in paths.getroot()
                           if node.tag.endswith("_path") and node.text],
    }


def main() -> None:
    """从本地可信镜像目录生成只读清单。

    :return: 清单以JSON写到标准输出。
    """
    parser = argparse.ArgumentParser(description="离线检查KeyMint依赖和UFS模块")
    for name in ("vendor", "ramdisk_modules", "vendor_dlkm"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    vendor = args.vendor.resolve(strict=True)
    entries = ["bin/hw/android.hardware.security.keymint-service-qti",
               "bin/qseecomd", "lib64/librpmb.so", "lib64/libdrmfs.so"]
    report = {
        "keymint": inspect_keymint(vendor),
        "services": {name: inspect_service(vendor, name) for name in entries},
        "ramdisk": inspect_modules(args.ramdisk_modules.resolve(strict=True)),
        "vendor_dlkm": inspect_modules(args.vendor_dlkm.resolve(strict=True)),
    }
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
