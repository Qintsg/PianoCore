# /// script
# requires-python = ">=3.11"
# dependencies = ["protobuf==7.37.1", "pyelftools==0.33"]
# ///
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 check-stock.py
# 作者 Codex
# 日期 2026-12-28
# 用同一槽位的vendor ramdisk和公开KMI或实际编译结果核对模块依赖，不加载模块。

import argparse
import csv
import json
import re
import subprocess
from dataclasses import dataclass
from graphlib import TopologicalSorter
from io import StringIO
from pathlib import Path

from elftools.elf.elffile import ELFFile
from google.protobuf import descriptor_pb2, message_factory, text_format

ROOTS = {
    "ufs": ("ufs_qcom", "ufshcd_crypto_qti", "qcom_ice", "phy_qcom_ufs_qmp_v4_sun",
            "mi_memory", "ufs_ffu"),
    "qtee": ("smcinvoke_dlkm", "qseecom_proxy", "si_core_module", "mem_object", "qcom_scm"),
}
CORE = ("ufshcd_alloc_host", "ufshcd_hba_enable", "ufshcd_crypto_enable")
HOOK = "__tracepoint_android_rvh_ufs_reprogram_all_keys"
QTI = "ufshcd_qti_hba_init_crypto_capabilities"
HIBERNATE_EXIT = "qcom_scm_hibernate_exit"


@dataclass(frozen=True)
class Module:
    """同一份模块中可由kmod和ELF核实的信息。"""

    dependencies: frozenset[str]
    imports: dict[str, int]
    exports: dict[str, int]
    local_core: tuple[str, ...]


def require(ok: bool, message: str) -> None:
    """遇到不支持的输入时停止检查。

    :param ok: 成立时继续。
    :param message: 错误说明。
    :return: 无。
    """
    if not ok:
        raise SystemExit(message)


def read_stg(path: Path, schema: Path) -> dict[str, int]:
    """只接受类型图根接口中有版本的已定义符号。

    :param path: Android发布的文本格式STG。
    :param schema: AOSP的stg.proto。
    :return: 接口名和版本。
    """
    descriptor = subprocess.check_output(
        ["protoc", "-I", str(schema.parent), "--descriptor_set_out=/dev/stdout", schema.name],
        cwd=schema.parent,
    )
    files = descriptor_pb2.FileDescriptorSet.FromString(descriptor)
    types = message_factory.GetMessages(files.file)
    graph = text_format.Parse(path.read_text(encoding="utf-8"), types["stg.proto.STG"]())
    require(graph.version == 2, "需要STG版本2")
    roots = [node for node in graph.interface if node.id == graph.root_id]
    require(len(roots) == 1, "需要唯一的STG根接口")
    root = roots[0]
    ids = set(root.symbol_id)
    require(len(ids) == len(root.symbol_id), "根接口的符号编号重复")
    result = {}
    for symbol in graph.elf_symbol:
        if symbol.id not in ids:
            continue
        ids.remove(symbol.id)
        require(symbol.is_defined and symbol.HasField("crc"), "接口缺少定义或符号版本")
        require(symbol.name not in result, f"接口名称重复 {symbol.name}")
        result[symbol.name] = symbol.crc
    require(not ids and "module_layout" in result, "根接口缺少符号或模块布局")
    return result


@dataclass(frozen=True)
class Policy:
    """Android GKI编译时的符号访问限制与同批内核模块的真实导出。"""

    allowed: frozenset[str]
    protected: frozenset[str]
    module_exports: dict[str, dict[str, int]]


def symbol_list(path: Path) -> frozenset[str]:
    """读取Kbuild使用的单列纯符号清单。

    :param path: 展平并排序的符号表。
    :return: 不含重复项的符号集合。
    """
    names = path.read_text(encoding="ascii").splitlines()
    require(bool(names) and names == sorted(set(names)), f"{path.name}为空、未排序或重复")
    for name in names:
        require(bool(re.fullmatch(r"[A-Za-z0-9_.]+", name)), f"{path.name}有无效条目")
    return frozenset(names)


def read_build(out: Path) -> tuple[dict[str, int], Policy]:
    """只把内建符号视为可直接使用的内核接口，另行核对系统模块及保护规则。

    :param out: 含Module.symvers及GKI保护清单的实际构建目录。
    :return: 内建接口和本次构建的导出限制。
    """
    result = {}
    modules = {}
    for entry in (out / "modules.order").read_text(encoding="utf-8").splitlines():
        name = normalize(Path(entry).stem)
        require(name not in modules, f"内核构建中模块重名 {name}")
        modules[name] = {}
    require(bool(modules), "本次构建没有模块")
    with (out / "Module.symvers").open(encoding="utf-8", newline="") as stream:
        for version, name, owner, _export, _namespace in csv.reader(stream, delimiter="\t"):
            if owner == "vmlinux":
                exports = result
            else:
                provider = normalize(Path(owner).name.removesuffix(".ko"))
                require(provider in modules, f"导出提供者未列入构建清单 {provider}")
                exports = modules[provider]
            require(name not in exports, f"{owner}重复导出 {name}")
            exports[name] = int(version, 16)
    require(result.get("module_layout", 0) != 0, "缺少启用模块版本检查的vmlinux记录")
    allowed = symbol_list(out / "abi_symbollist.raw")
    protected = symbol_list(out / "include/config/abi_gki_protected_exports")
    return result, Policy(allowed, protected, modules)


def versions(path: Path, flag: str) -> dict[str, int]:
    """请kmod读取ELF内的符号版本。

    :param path: 可信本地模块副本的绝对路径。
    :param flag: 只读的导入或导出查询选项。
    :return: 符号版本表。
    """
    data = subprocess.check_output(["modprobe", "-C", "/dev/null", flag, path], text=True)
    result = {}
    for version, name in csv.reader(StringIO(data), delimiter="\t"):
        require(name not in result, f"{path.name}中符号重复 {name}")
        result[name] = int(version, 16)
    return result


def normalize(name: str) -> str:
    """按kmod规则统一名称中的连字符。

    :param name: 模块名。
    :return: 可比较的模块名。
    """
    require(bool(re.fullmatch(r"[A-Za-z0-9_.-]+", name)), "模块名含意外字符")
    return name.replace("-", "_")


def read_module(path: Path) -> Module:
    """核实模块架构、硬依赖和版本表，检查UFS核心函数的归属。

    :param path: 解包后的原厂模块。
    :return: 模块接口和本地定义。
    """
    require(path.is_file() and not path.is_symlink(), "只接受可信副本目录中的普通文件")
    actual = subprocess.check_output(["modinfo", "-F", "name", path], text=True).strip()
    actual = normalize(actual)
    require(normalize(path.stem) == actual, f"模块名称与文件不符 {path.name}")
    raw = subprocess.check_output(["modinfo", "-F", "depends", path], text=True)
    deps, = csv.reader(StringIO(raw))
    local_core = []
    imports = versions(path, "--show-modversions")
    require("module_layout" in imports, f"{path.name}缺少模块布局版本")
    with path.open("rb") as stream:
        elf = ELFFile(stream)
        require(elf["e_machine"] == "EM_AARCH64" and elf["e_type"] == "ET_REL"
                and elf.little_endian and elf.has_section("__versions"),
                f"{path.name}缺少ARM64模块版本表")
        exported = elf.has_section("__ksymtab") or elf.has_section("__ksymtab_gpl")
        symbols = elf.get_section_by_name(".symtab")
        require(symbols is not None, f"{path.name}缺少符号表")
        for symbol in symbols.iter_symbols():
            if symbol["st_shndx"] == "SHN_UNDEF" and symbol["st_info"]["bind"] == "STB_GLOBAL":
                require(symbol.name in imports, f"{path.name}缺少导入版本 {symbol.name}")
            if actual == "ufs_qcom" and symbol.name in CORE and (
                symbol["st_info"]["type"] == "STT_FUNC" and isinstance(symbol["st_shndx"], int)
            ):
                local_core.append(symbol.name)
    exports = versions(path, "--show-exports") if exported else {}
    return Module(frozenset(normalize(dep) for dep in deps), imports, exports, tuple(sorted(local_core)))


def load_modules(directory: Path, full: bool = True) -> dict[str, Module]:
    """读取单个槽位，为每个名称只保留一个来源。

    :param directory: 同槽的模块目录。
    :param full: 是否遍历全部模块。关闭时只读UFS和QTEE依赖。
    :return: 以模块名作为键的原厂模块。
    """
    paths = {}
    for path in sorted(directory.glob("*.ko")):
        name = normalize(path.stem)
        require(name not in paths, f"模块重名 {name}")
        paths[name] = path
    require(bool(paths), "指定目录没有.ko模块")
    pending = list(paths) if full else [name for roots in ROOTS.values() for name in roots]
    modules = {}
    while pending:
        name = pending.pop()
        if name in modules:
            continue
        require(name in paths, f"启动镜像缺少模块 {name}")
        modules[name] = read_module(paths[name])
        if not full:
            pending.extend(sorted(modules[name].dependencies))
    return modules


def supplement(modules: dict[str, Module], vendor: Path | None, system: Path | None,
               policy: Policy | None) -> tuple[set[str], dict[str, Module]]:
    """加入同槽vendor_dlkm以及硬依赖引入的system_dlkm模块。

    :param modules: 从vendor ramdisk读取的原厂模块。
    :param vendor: vendor_dlkm的lib/modules目录。
    :param system: system_dlkm中单个内核版本的模块目录。
    :param policy: 有完整内核导出时，另外读取整套系统模块并独立核对。
    :return: 硬依赖使用的系统模块名和单独检查的系统模块集合。
    """
    if vendor is not None:
        for name, module in load_modules(vendor.resolve(strict=True)).items():
            require(name not in modules or modules[name] == module,
                    f"两个原厂目录的接口不一致 {name}")
            modules[name] = module
    added = set()
    if system is None:
        return added, {}
    candidates = {}
    for path in sorted(system.resolve(strict=True).rglob("*.ko")):
        name = normalize(path.stem)
        require(name not in candidates, f"system_dlkm内重名 {name}")
        candidates[name] = path
    if policy:
        require(candidates.keys() == policy.module_exports.keys(),
                "system_dlkm与本次内核构建的模块清单不一致")
    system_image = {}
    missing = {dep for mod in modules.values() for dep in mod.dependencies} - modules.keys()
    pending = set(candidates) if policy else missing.copy()
    while pending:
        name = pending.pop()
        require(name in candidates, f"system_dlkm缺少依赖 {name}")
        signature = subprocess.check_output(["modinfo", "-F", "sig_id", candidates[name]], text=True)
        require(signature.strip() == "PKCS#7", f"系统依赖缺少签名标记 {name}")
        module = read_module(candidates[name])
        system_image[name] = module
        pending.update(module.dependencies - modules.keys() - system_image.keys())
    # 两份清单中的同名模块分别保留，系统副本不能覆盖首次挂载前使用的模块。
    while missing:
        name = missing.pop()
        require(name in system_image, f"system_dlkm缺少依赖 {name}")
        added.add(name)
        modules[name] = system_image[name]
        missing.update(modules[name].dependencies - modules.keys())
    return added, system_image if policy else {}


def closure(modules: dict[str, Module], roots: tuple[str, ...]) -> set[str]:
    """按modinfo的硬依赖递归查找加载所需的模块。

    :param modules: 原厂模块清单。
    :param roots: 起点模块名。
    :return: 包含起点的完整硬依赖集合。
    """
    graph = {}
    pending = list(roots)
    while pending:
        name = pending.pop()
        if name in graph:
            continue
        require(name in modules, f"缺少原厂模块 {name}")
        graph[name] = modules[name].dependencies
        pending.extend(graph[name])
    return set(TopologicalSorter(graph).static_order())


def storage_transport(modules: dict[str, Module]) -> dict[str, str]:
    """核对早期模块的实际提供方，区分QTEE通信、硬件槽编程和休眠授权。

    :param modules: 已核对硬依赖的同槽模块。
    :return: 三条存储调用所依赖的模块名。符号版本由接口检查统一核对。
    """
    paths = {}
    for consumer, symbol, provider in (
        ("smcinvoke_dlkm", "provide_qseecom_kernel_fun_ops", "qseecom_proxy"),
        ("ufshcd_crypto_qti", "qcom_ice_program_key_hwkm", "qcom_ice"),
        ("qcom_ice", "qcom_scm_config_set_ice_key", "qcom_scm"),
    ):
        require(symbol in modules[consumer].imports and symbol in modules[provider].exports,
                f"没有确认原厂模块依赖 {consumer} -> {provider} ({symbol})")
        paths[consumer] = provider
    return paths


def check_interfaces(modules: dict[str, Module], reference: dict[str, int], scope: set[str],
                     system: set[str], policy: Policy | None) -> dict:
    """核对一个独立加载集合的导出与导入，不能跨集合解析同名提供者。

    :param modules: 本次核对的模块。
    :param reference: 公开接口或内建内核的导出版本。
    :param scope: 已经确认硬依赖完整的待查模块名。
    :param system: 来自system_dlkm的模块名。
    :param policy: 构建产生的符号访问限制。
    :return: 版本核对数量和需要进一步处理的差异。
    """
    providers = {}
    errors = []
    for name in sorted(scope):
        for symbol in modules[name].exports:
            require(symbol not in providers, f"同一批模块重复导出 {symbol}")
            providers[symbol] = name
            if policy and name not in system and symbol in policy.protected:
                errors.append([name, symbol, "protected_export"])
            if symbol in reference:
                require(not policy, f"原厂模块与内核重复导出 {symbol}")
                require(modules[name].exports[symbol] == reference[symbol],
                        f"模块的导出版本与STG不同 {symbol}")
    if policy:
        for name in sorted(system):
            require(name in policy.module_exports, f"本次构建缺少系统模块 {name}")
            expected = policy.module_exports[name]
            for symbol in sorted(expected.keys() | modules[name].exports.keys()):
                if expected.get(symbol) != modules[name].exports.get(symbol):
                    errors.append([name, symbol, "system_export_version"])
    checked = 0
    from_modules = 0
    for name in sorted(scope):
        mod = modules[name]
        for symbol, version in mod.imports.items():
            checked += 1
            provider = providers.get(symbol)
            if (policy and name not in system and (not provider or provider in system)
                    and symbol not in policy.allowed):
                errors.append([name, symbol, "restricted_import"])
            if provider is not None:
                if provider not in mod.dependencies:
                    errors.append([name, symbol, "undeclared_provider", provider])
                    continue
                expected = modules[provider].exports[symbol]
                from_modules += 1
            else:
                expected = reference.get(symbol)
            if expected is None:
                errors.append([name, symbol, "missing"])
            elif version != expected:
                errors.append([name, symbol, "version", hex(version), hex(expected)])
    return {
        "checked_modules": len(scope),
        "checked_imports": checked,
        "module_imports": from_modules,
        # 公开的TrustZone恢复通知是可选接口，出现同名符号不能证明存储授权成功。
        "scm_hibernate_exit": {
            "module_provider": providers.get(HIBERNATE_EXIT),
            "imported_by": sorted(n for n in scope if HIBERNATE_EXIT in modules[n].imports),
            "in_reference": HIBERNATE_EXIT in reference,
        },
        "errors": sorted(errors),
    }


def audit(modules: dict[str, Module], reference: dict[str, int], all_modules: bool,
          system: set[str], policy: Policy | None) -> dict:
    """区分内建和模块提供者，遇到重复或版本不匹配时保留证据。

    :param modules: 原厂模块清单。
    :param reference: STG根接口或vmlinux导出。
    :param all_modules: 是否同时检查其他子系统。
    :param system: 来自system_dlkm的模块，这里只验证签名标记。
    :param policy: 由实际GKI构建产生的限制。STG检查不包含此项。
    :return: 无设备标识的检查结果。
    """
    groups = {key: closure(modules, names) for key, names in ROOTS.items()}
    scope = set.union(*groups.values())
    if all_modules:
        scope = closure(modules, tuple(modules))
    interfaces = check_interfaces(modules, reference, scope, system, policy)
    ufs = modules["ufs_qcom"]
    require(QTI in ufs.imports and QTI in modules["ufshcd_crypto_qti"].exports,
            "未识别当前UFS加密模块组合")
    require(HOOK in ufs.imports, "UFS主机未引用受限钩子")
    return {
        "reference": "vmlinux" if policy else "stg",
        "system_modules_requiring_trust": sorted(system),
        "gki_policy": {"allowed": len(policy.allowed), "protected": len(policy.protected),
                       "system_exports": sum(len(modules[n].exports) for n in system)}
                      if policy else None,
        "reference_symbols": len(reference),
        "storage_module_providers": storage_transport(modules),
        "dependencies": {key: sorted(group) for key, group in groups.items()},
        "group_results": {
            key: {"modules": len(group), "imports": sum(len(modules[m].imports) for m in group),
                  "errors": sum(row[0] in group for row in interfaces["errors"])}
            for key, group in groups.items()
        },
        **interfaces,
        "ufs_imports": len(ufs.imports),
        "qti_version": hex(ufs.imports[QTI]),
        "ufs_local_core": ufs.local_core,
        "ufs_implementation": "vendor_core" if set(ufs.local_core) == set(CORE) else "unverified",
        "hook_consumers": sorted(n for n in scope if HOOK in modules[n].imports),
        "hook_registration_candidates": sorted(
            n for n in scope if {HOOK, "android_rvh_probe_register"} <= modules[n].imports.keys()
        ),
    }


def main() -> None:
    """执行离线接口核对。

    :return: 仅在选择范围内的导入版本可解释时返回成功。
    """
    parser = argparse.ArgumentParser(description="核对原厂UFS和QTEE硬依赖，不能证明授权和运行时兼容性")
    parser.add_argument("modules", type=Path, help="同槽vendor ramdisk的lib/modules目录")
    parser.add_argument("--abi", type=Path, required=True, help="Android的abi_gki_aarch64.stg")
    parser.add_argument("--schema", type=Path, required=True, help="与--abi配套的AOSP stg.proto")
    parser.add_argument("--gki-out", type=Path, help="同时检查本次内核构建的真实导出及保护规则")
    parser.add_argument("--all", action="store_true", help="扩展至当前目录的所有模块")
    parser.add_argument("--vendor-dlkm", type=Path, help="同槽vendor_dlkm的lib/modules目录")
    parser.add_argument("--system-dlkm", type=Path, help="同槽system_dlkm的模块版本目录")
    args = parser.parse_args()
    if not args.all and (args.vendor_dlkm or args.system_dlkm):
        parser.error("附加模块目录要求同时指定--all")
    system = set()
    system_image = {}
    stg = read_stg(args.abi, args.schema.resolve(strict=True))
    symbols = stg
    policy = None
    if args.gki_out:
        symbols, policy = read_build(args.gki_out.resolve(strict=True))
        require(policy.allowed == stg.keys(), "实际KMI清单与STG根接口集合不一致")
    modules = load_modules(args.modules.resolve(strict=True), args.all)
    if args.vendor_dlkm or args.system_dlkm:
        # 首次挂载之前需要的模块必须来自ramdisk，不能由后续挂载的分区补齐。
        for roots in ROOTS.values():
            closure(modules, roots)
        system, system_image = supplement(modules, args.vendor_dlkm, args.system_dlkm, policy)
    result = audit(modules, symbols, args.all, system, policy)
    if system_image:
        scope = closure(system_image, tuple(system_image))
        result["system_image"] = {
            **check_interfaces(system_image, symbols, scope, scope, policy),
            "vendor_overlap": sorted((modules.keys() - system) & scope),
            "exports": sum(len(module.exports) for module in system_image.values()),
        }
    if policy:
        exports = symbols.copy()
        for owner, table in policy.module_exports.items():
            require(exports.keys().isdisjoint(table), f"GKI导出冲突 {owner}")
            exports.update(table)
        result["kmi"] = {
            "declared": len(stg),
            "missing": sorted(stg.keys() - exports.keys()),
            "different_versions": sorted(
                name for name in stg.keys() & exports.keys() if stg[name] != exports[name]
            ),
        }
    print(json.dumps(result, indent=2, ensure_ascii=False))
    if result["errors"] or (system_image and result["system_image"]["errors"]) or (
        policy and (result["kmi"]["missing"] or result["kmi"]["different_versions"])
    ):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
