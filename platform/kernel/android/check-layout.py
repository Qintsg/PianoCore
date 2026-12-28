# /// script
# requires-python = ">=3.11"
# dependencies = ["pyelftools==0.33"]
# ///
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 check-layout.py
# 作者 Codex
# 日期 2026-12-28
# 只读比较两份ARM64内核的BTF成员布局，分别报告原厂模块的私有分配和公共接口。

import argparse
import json
import subprocess
import tempfile
from pathlib import Path

from kernel_elf import kernel_elf, linker_data

TYPES = (
    "Scsi_Host", "scsi_host_template", "scsi_device", "ufs_hba", "ufs_hba_variant_ops",
    "tracepoint", "tracepoint_func", "dev_pm_ops", "device", "blk_crypto_profile",
    "blk_crypto_key", "blk_crypto_keyslot", "blk_crypto_ll_ops", "blk_crypto_config",
    "bio", "bio_crypt_ctx", "request", "request_queue", "block_device", "gendisk",
    "mapped_device", "dm_table", "dm_target", "dm_io", "bio_list", "default_key_c",
    "fscrypt_keyring", "fscrypt_master_key", "fscrypt_master_key_secret",
    "fscrypt_prepared_key", "fscrypt_inode_info",
)
Layout = tuple[int, tuple[tuple[str, int, int], ...]]


def read_btf(path: Path) -> list[dict]:
    """通过libbpf读取标准ELF或由本机启动内核生成的ELF。

    :param path: 指定内核副本。禁止把运行中内核的BTF作为模块的隐含基准。
    :return: bpftool输出的类型列表。
    """
    with tempfile.TemporaryDirectory() as work:
        with path.open("rb") as stream:
            elf = kernel_elf(stream)
            if not elf.has_section(".BTF"):
                # vmlinux-to-elf把Image放在.kernel中，按内核链接脚本的实际边界取出BTF。
                path = Path(work) / "vmlinux.btf"
                path.write_bytes(linker_data(elf, "__start_BTF", "__stop_BTF", {".kernel"}))
        result = subprocess.check_output(["bpftool", "-j", "btf", "dump", "file",
                                          path.resolve(strict=True), "format", "raw"])
    return json.loads(result)["types"]


def layouts(path: Path) -> dict[str, Layout]:
    """记录直接成员的名字、位偏移和位域长度，忽略仅在单次编译中有效的类型编号。

    :param path: 未剥离BTF的内核ELF。
    :return: 唯一且完整的结构布局。
    """
    found = {}
    for item in read_btf(path):
        name = item["name"]
        if item["kind"] != "STRUCT" or name not in TYPES:
            continue
        members = tuple((m["name"], m["bits_offset"], m.get("bitfield_size", 0))
                        for m in item["members"])
        layout = item["size"], members
        if name in found and found[name] != layout:
            raise ValueError(f"一个内核含多份不同的结构定义 {name}")
        found[name] = layout
    if missing := set(TYPES) - found.keys():
        raise ValueError(f"缺少结构定义 {sorted(missing)}")
    return found


def offset(fields: Layout, name: str) -> int:
    """取得指定成员相对结构起点的字节偏移。

    :param fields: 结构尺寸及其直接成员。
    :param name: 唯一的非位域成员名称。
    :return: 字节数。
    """
    bits, = [pos for field, pos, width in fields[1] if name == field and not width]
    if bits % 8:
        raise ValueError(f"成员不在字节边界 {name}")
    return bits // 8


def check_module(stock: dict[str, Layout], module: Path) -> dict:
    """核实原厂模块与同槽启动内核的主机接口，单独列出私有区证据。

    :param stock: 原厂内建内核的结构。
    :param module: 同一槽位的ufs_qcom.ko。
    :return: 各项观测值，私有区不作类型互换承诺。
    """
    tool = Path(__file__).resolve().parents[2] / "boot/switch/tools/audit-ufs-hook.py"
    report = json.loads(subprocess.check_output(["uv", "run", tool, module.resolve(strict=True)]))
    allocation = report["allocation"]
    if (allocation["template_bytes"] != stock["scsi_host_template"][0]
            or report["restore"]["hostdata_offset"] != offset(stock["Scsi_Host"], "hostdata")
            or offset(stock["dev_pm_ops"], "restore") != 7 * 8):
        raise ValueError("原厂模块的SCSI主机接口或恢复回调位置与内核不一致")
    return {
        "scsi_host_template_bytes": allocation["template_bytes"],
        "scsi_hostdata_offset": report["restore"]["hostdata_offset"],
        "vendor_private_bytes": allocation["host_private_bytes"],
        "builtin_hba_bytes": stock["ufs_hba"][0],
        "vendor_link_state_offset": report["restore"]["link_state_offset"],
        "builtin_link_state_offset": offset(stock["ufs_hba"], "uic_link_state"),
        "vendor_crypto_profile_offset": report["crypto_profile_offset"],
        "builtin_crypto_profile_offset": offset(stock["ufs_hba"], "crypto_profile"),
    }


def main() -> None:
    """根据所给文件核对公共布局和原厂UFS模块证据。

    :return: 找到布局变化时以非零状态退出。
    """
    parser = argparse.ArgumentParser(description="离线核对ARM64内核布局，不加载模块")
    parser.add_argument("stock", type=Path, help="同一槽位由启动内核还原的ELF")
    parser.add_argument("module", type=Path, help="同一槽位的ufs_qcom.ko")
    parser.add_argument("--candidate", type=Path, help="带BTF的候选vmlinux")
    args = parser.parse_args()
    stock = layouts(args.stock)
    result = {"stock": check_module(stock, args.module),
              "sizes": {name: stock[name][0] for name in TYPES}}
    if args.candidate:
        other = layouts(args.candidate)
        result["changed"] = [name for name in TYPES if other[name] != stock[name]]
    print(json.dumps(result, indent=2))
    if result.get("changed"):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
