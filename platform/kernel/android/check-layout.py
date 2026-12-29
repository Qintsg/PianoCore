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

from elftools.elf.elffile import ELFFile
from elftools.elf.enums import ENUM_RELOC_TYPE_AARCH64 as RELOC
from elftools.elf.relocation import RelocationSection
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
STORAGE_STRUCTS = (
    "f2fs_hybrid_info", "f2fs_die_info", "f2fs_vip_manager", "vip_inode_sorted",
    "vip_inode_unsorted", "xiaomi_fastdiscard_info",
)
STORAGE_FUNCTIONS = (
    "device_hybrid_capable", "f2fs_hw_support_hybrid", "f2fs_hw_hybrid_get_avail",
    "f2fs_get_alloc_range", "f2fs_update_die_usage", "f2fs_disable_hybrid",
    "f2fs_hybrid_die_info_show", "f2fs_vip_bsearch", "f2fs_vip_insert", "f2fs_vip_remove",
    "fastunmap_cmd_count_show", "fastunmap_cmd_count_store", "multi_unmap_len_max_show",
    "queue_max_discard_segments_show", "queue_max_discard_segments_store",
)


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


def storage_shapes(types: dict[int, dict], *, expand: bool) -> dict[str, dict]:
    """按同一份BTF核对存储结构的直接成员和函数原型。

    :param types: 当前内核的BTF类型表。
    :param expand: 展开类型别名，保留整数的存储大小、位宽、偏移和编码。
    :return: 以类型名和函数名为索引的公开声明。
    """
    def type_name(identifier: int, alias: str | None = None) -> str:
        """保留指针、限定符和数组长度，不递归展开具名结构的成员。

        :param identifier: 单个内核中的BTF类型编号。
        :param alias: 直接指向匿名结构、联合或枚举的类型别名。
        :return: 不含本次编译编号的类型描述。
        """
        if not identifier:
            return "void"
        item = types[identifier]
        kind = item["kind"]
        if kind in ("PTR", "CONST", "VOLATILE", "RESTRICT"):
            return f"{kind.lower()}({type_name(item['type_id'])})"
        if kind == "ARRAY":
            return f"array[{item['nr_elems']}]({type_name(item['type_id'])})"
        if item["name"] == "(anon)":
            # atomic64_t这类匿名结构只有别名可供跨内核识别。
            if alias and kind in ("STRUCT", "UNION", "ENUM", "ENUM64"):
                return f"{kind.lower()} {alias}(bytes={item['size']})"
            raise ValueError("存储声明出现无法按名称核对的匿名类型")
        if kind == "FWD":
            return item["fwd_kind"] + " " + item["name"]
        if kind in ("STRUCT", "UNION", "ENUM", "ENUM64"):
            return kind.lower() + " " + item["name"]
        if expand and kind == "TYPEDEF":
            return type_name(item["type_id"], item["name"])
        if expand and kind == "INT":
            return (f"{item['name']}(bytes={item['size']},bits={item['nr_bits']},"
                    f"offset={item['bits_offset']},encoding={item['encoding']})")
        if kind in ("TYPEDEF", "INT"):
            return item["name"]
        raise ValueError(f"不支持的存储声明类型 {kind}")

    shapes = {}
    for item in types.values():
        name = item["name"]
        if item["kind"] == "STRUCT" and name in STORAGE_STRUCTS:
            shape = {"bytes": item["size"], "members": [
                (m["name"], type_name(m["type_id"]), m["bits_offset"], m.get("bitfield_size", 0))
                for m in item["members"]
            ]}
        elif item["kind"] == "FUNC" and name in STORAGE_FUNCTIONS:
            proto = types[item["type_id"]]
            shape = {"return": type_name(proto["ret_type_id"]),
                     "args": [type_name(p["type_id"]) for p in proto["params"]]}
        else:
            continue
        if name in shapes and shapes[name] != shape:
            raise ValueError(f"同一内核含多份不同的存储声明 {name}")
        shapes[name] = shape
    return shapes


def storage_declarations(path: Path) -> tuple[dict[str, dict], dict[str, dict]]:
    """从同一份输入保留原始声明和展开别名后的声明。

    :param path: 原厂或候选内核ELF。
    :return: 两组按名称索引的声明。
    """
    types = {item["id"]: item for item in read_btf(path)}
    return storage_shapes(types, expand=False), storage_shapes(types, expand=True)


def layouts(path: Path, names: tuple[str, ...] = TYPES) -> dict[str, Layout]:
    """记录直接成员的名字、位偏移和位域长度，忽略仅在单次编译中有效的类型编号。

    :param path: 未剥离BTF的内核ELF。
    :param names: 本次核对的结构名。
    :return: 唯一且完整的结构布局。
    """
    found = {}
    for item in read_btf(path):
        name = item["name"]
        if item["kind"] != "STRUCT" or name not in names:
            continue
        members = tuple((m["name"], m["bits_offset"], m.get("bitfield_size", 0))
                        for m in item["members"])
        layout = item["size"], members
        if name in found and found[name] != layout:
            raise ValueError(f"一个内核含多份不同的结构定义 {name}")
        found[name] = layout
    if missing := set(names) - found.keys():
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


def static_target(elf: ELFFile, name: str, size: int, pos: int, kind: str) -> str | None:
    """按ARM64模块的绝对地址重定位查找静态指针目标。

    :param elf: 未加载的ARM64模块。
    :param name: 源码中的表名，允许LLVM为局部对象添加后缀。
    :param size: 由配套启动内核BTF取得的表长。
    :param pos: 指针在表中的字节偏移。
    :param kind: 目标应为函数或数据对象。
    :return: 唯一目标名称。仅初始值为零且没有对应重定位时返回空值。
    """
    symbols = elf.get_section_by_name(".symtab")
    if elf["e_type"] != "ET_REL" or symbols is None:
        raise ValueError("需要含符号表的原厂模块")
    obj, = (s for s in symbols.iter_symbols() if s.name == name or s.name.startswith(name + ".llvm."))
    idx = obj["st_shndx"]
    if not isinstance(idx, int) or obj["st_info"]["type"] != "STT_OBJECT" or obj["st_size"] != size:
        raise ValueError(f"模块对象与启动内核布局不符 {name}")
    data = elf.get_section(idx)
    start = obj["st_value"]
    at = start + pos
    if (data["sh_type"] != "SHT_PROGBITS" or not 0 <= start <= data["sh_size"] - size
            or not 0 <= pos <= size - 8 or at % 8 or any(data.data()[at:at + 8])):
        raise ValueError(f"无法确认静态指针 {name}")
    refs = [(sec, r) for sec in elf.iter_sections()
            if isinstance(sec, RelocationSection) and sec["sh_info"] == idx
            for r in sec.iter_relocations() if abs(r["r_offset"] - at) < 8]
    if not refs:
        return None
    (section, ref), = refs
    if (not section.is_RELA() or ref["r_offset"] != at
            or ref["r_info_type"] != RELOC["R_AARCH64_ABS64"]):
        raise ValueError(f"不支持的指针重定位 {name}")
    base = elf.get_section(section["sh_link"]).get_symbol(ref["r_info_sym"])
    target = base["st_value"] + ref["r_addend"]
    if (not isinstance(base["st_shndx"], int)
            or not 0 <= target < elf.get_section(base["st_shndx"])["sh_size"]):
        raise ValueError(f"无法在模块内定位 {name}的目标")
    match, = (s for s in symbols.iter_symbols() if s["st_shndx"] == base["st_shndx"]
              and s["st_value"] == target and s["st_info"]["type"] == kind and s.name)
    return match.name


def power_tables(stock: Path, modules: Path) -> dict:
    """以原厂UFS平台设备为参照，检查安全通信和存储驱动的静态恢复入口。

    :param stock: 与模块同批的启动内核ELF。
    :param modules: vendor ramdisk解包后的模块目录。
    :return: 平台驱动指向的电源管理表和表内的恢复函数。
    """
    types = layouts(stock, ("platform_driver", "device_driver", "dev_pm_ops"))
    driver = types["platform_driver"]
    ops = types["dev_pm_ops"]
    pm = offset(driver, "driver") + offset(types["device_driver"], "pm")
    result = {}
    for module, name, probe in (
        ("ufs_qcom", "ufs_qcom_pltform", "ufs_qcom_probe"),
        ("qcom-scm", "qcom_scm_driver", "qcom_scm_probe"),
        ("qcom-scm", "qtee_shmbridge_driver", "qtee_shmbridge_probe"),
        ("qcom_ice", "qcom_ice_driver", "qcom_ice_probe"),
        ("smcinvoke_dlkm", "smcinvoke_plat_driver", "smcinvoke_probe"),
        ("mem_object", "mem_object_plat_driver", "mem_object_probe"),
    ):
        path = modules / (module + ".ko")
        if not path.is_file() or path.is_symlink():
            raise ValueError(f"缺少原厂模块 {module}")
        with path.open("rb") as stream:
            elf = kernel_elf(stream)
            # 先核对同一张表中的已知探测函数，避免把缺少重定位的模块误判为空表。
            if static_target(elf, name, driver[0], offset(driver, "probe"), "STT_FUNC") != probe:
                raise ValueError(f"探测入口与原厂驱动不符 {name}")
            table = static_target(elf, name, driver[0], pm, "STT_OBJECT")
            restore = None
            if table is not None:
                restore = static_target(elf, table, ops[0], offset(ops, "restore"), "STT_FUNC")
            if module == "ufs_qcom" and (table != "ufs_qcom_pm_ops" or not restore):
                raise ValueError("缺少原厂UFS恢复入口")
            result[name] = {"pm": table, "restore": restore}
    return result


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
    parser.add_argument("module", type=Path, nargs="?", help="同一槽位的ufs_qcom.ko")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--storage", action="store_true", help="单独核对原厂存储声明，无需UFS模块")
    mode.add_argument("--power", type=Path, metavar="MODULES", help="检查目录中六个原厂平台驱动的静态电源表")
    parser.add_argument("--candidate", type=Path, help="带BTF的候选vmlinux")
    args = parser.parse_args()
    if args.power:
        if args.module or args.candidate:
            parser.error("电源表检查只接受同批的启动内核和原厂模块目录")
        print(json.dumps(power_tables(args.stock, args.power), indent=2))
        return
    if args.storage:
        if args.module:
            parser.error("存储声明检查只读取内核ELF，不接受模块参数")
        baseline, original = storage_declarations(args.stock)
        if missing := set(STORAGE_STRUCTS + STORAGE_FUNCTIONS) - baseline.keys():
            raise ValueError(f"原厂内核缺少存储声明 {sorted(missing)}")
        result = {"stock": baseline}
        if args.candidate:
            candidate, resolved = storage_declarations(args.candidate)
            changed = {}
            aliases = []
            differences = {}
            for name, shape in baseline.items():
                if name not in candidate:
                    changed[name] = None
                    continue
                if original[name] != resolved[name]:
                    differences[name] = {"stock": original[name], "candidate": resolved[name]}
                elif shape != candidate[name]:
                    aliases.append(name)
                else:
                    continue
                changed[name] = candidate[name]
            result.update(changed=changed, typedef_only=sorted(aliases),
                          resolved_changes=differences)
        print(json.dumps(result, indent=2))
        if result.get("changed"):
            raise SystemExit(1)
        return
    if not args.module:
        parser.error("主机布局检查需要同槽位的ufs_qcom.ko")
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
