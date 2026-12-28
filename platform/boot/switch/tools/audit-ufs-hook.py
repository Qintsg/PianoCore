# /// script
# requires-python = ">=3.11"
# dependencies = ["pyelftools==0.33", "capstone==5.0.6"]
# ///
# SPDX-License-Identifier: MIT
# 项目 PianoSwitch
# 文件 audit-ufs-hook.py
# 作者 Codex
# 日期 2026-12-28
# 只读核对原厂ARM64模块的UFS钩子返回分支，不执行模块。

import argparse
import errno
import json
from pathlib import Path

from capstone import CS_ARCH_ARM64, CS_MODE_LITTLE_ENDIAN, Cs
from capstone.arm64 import ARM64_OP_IMM, ARM64_REG_W0
from elftools.elf.elffile import ELFFile
from elftools.elf.enums import ENUM_RELOC_TYPE_AARCH64 as RELOC
from elftools.elf.relocation import RelocationSection

HOOK = "__traceiter_android_rvh_ufs_reprogram_all_keys"
COMMON = "blk_crypto_reprogram_all_keys"
ENABLE = "ufshcd_crypto_enable"


def require(valid: bool, reason: str) -> None:
    """对未识别的实现停止推断。

    :param valid: 检查是否通过。
    :param reason: 未通过的原因。
    :return: 无。
    """
    if not valid:
        raise ValueError(reason)


def calls(elf: ELFFile) -> dict[int, str]:
    """提取代码段内已命名的跳转和调用。

    :param elf: 模块ELF对象。
    :return: 指令偏移到符号名称的映射。
    """
    index = elf.get_section_index(".text")
    rel, = [s for s in elf.iter_sections()
            if isinstance(s, RelocationSection) and s["sh_info"] == index]
    symbols = elf.get_section(rel["sh_link"])
    local = {s["st_value"]: s.name for s in symbols.iter_symbols()
             if s["st_shndx"] == index and s["st_info"]["type"] == "STT_FUNC"}
    result = {}
    for r in rel.iter_relocations():
        if r["r_info_type"] not in (RELOC["R_AARCH64_JUMP26"], RELOC["R_AARCH64_CALL26"]):
            continue
        symbol = symbols.get_symbol(r["r_info_sym"])
        if symbol["st_shndx"] == index:
            name = local.get(symbol["st_value"] + r["r_addend"])
        else:
            name = symbol.name if r["r_addend"] == 0 else None
        if name:
            result[r["r_offset"]] = name
    return result


def verify_restore(elf: ELFFile, refs: dict[int, str], decoder: Cs) -> dict:
    """检查主机和设备逻辑单元的恢复入口，区分链路唤醒和重置两条路径。

    :param elf: 同一个原厂UFS模块。
    :param refs: 包括本地函数的调用重定位。
    :param decoder: ARM64指令解码器。
    :return: 恢复表的目标及当前编译版本可验证的直接调用。
    """
    table = elf.get_section_by_name(".symtab")
    text = elf.get_section_index(".text")
    callbacks = {}
    # 6.6的include/linux/pm.h中，restore为dev_pm_ops第八个函数指针。
    for name, expected in (("ufs_qcom_pm_ops", "ufs_qcom_system_restore"),
                           ("ufshcd_wl_pm_ops", "ufshcd_wl_resume")):
        ops, = table.get_symbol_by_name(name)
        target, = table.get_symbol_by_name(expected)
        require(ops["st_info"]["type"] == "STT_OBJECT" and ops["st_size"] >= 8 * 8
                and target["st_shndx"] == text and target["st_info"]["type"] == "STT_FUNC",
                f"恢复入口类型变化 {name}")
        rel, = [s for s in elf.iter_sections()
                if isinstance(s, RelocationSection) and s["sh_info"] == ops["st_shndx"]]
        ref, = [r for r in rel.iter_relocations() if r["r_offset"] == ops["st_value"] + 7 * 8]
        base = elf.get_section(rel["sh_link"]).get_symbol(ref["r_info_sym"])
        require(ref["r_info_type"] == RELOC["R_AARCH64_ABS64"] and base["st_shndx"] == text
                and base["st_value"] + ref["r_addend"] == target["st_value"],
                f"恢复回调变化 {name}")
        callbacks[name] = expected

    edges = {
        "ufs_qcom_system_restore": "ufshcd_system_restore",
        "ufshcd_system_restore": "ufshcd_system_resume",
        "ufs_qcom_resume": "qcom_ice_resume",
        "ufshcd_wl_resume": "__ufshcd_wl_resume",
        "ufshcd_reset_and_restore": "ufshcd_host_reset_and_restore",
        "ufshcd_host_reset_and_restore": "ufshcd_hba_enable",
    }
    for caller, callee in edges.items():
        func, = table.get_symbol_by_name(caller)
        start = func["st_value"]
        require(func["st_shndx"] == text and any(
            start <= addr < start + func["st_size"] and target == callee
            for addr, target in refs.items()), f"未确认调用 {caller} → {callee}")

    wl, = table.get_symbol_by_name("__ufshcd_wl_resume")
    start = wl["st_value"]
    end = start + wl["st_size"]
    instructions = {i.address: i for i in decoder.disasm(
        elf.get_section(text).data()[start:end], start)}
    wake, = [a for a in instructions if refs.get(a) == "ufshcd_uic_hibern8_exit"]
    reset, = [a for a in instructions if refs.get(a) == "ufshcd_reset_and_restore"]
    # 对应include/ufs/ufshcd.h的UIC_LINK_OFF_STATE和UIC_LINK_HIBERN8_STATE。
    block = [instructions[wake + 4 * n] for n in range(-4, 5)]
    require([i.mnemonic for i in block] ==
            ["cbz", "cmp", "b.ne", "mov", "bl", "cbnz", "mov", "str", "b"],
            "唤醒分支已变化")
    off, mode, other, _, _, failed, active, save, success = block
    require(off.operands[0].reg == mode.operands[0].reg and mode.op_str == "w8, #2"
            and off.operands[1].imm == wake + 20 and reset == wake + 36
            and [instructions[a].mnemonic for a in range(wake + 20, reset + 4, 4)] ==
            ["adrp", "add", "bl", "mov", "bl"]
            and refs.get(reset - 8) == "ufsdbg_set_err_state"
            and failed.operands[0].reg == ARM64_REG_W0 and failed.operands[1].imm > reset
            and active.op_str == "w8, #1" and save.op_str == "w8, [x19, #0x54]"
            and reset < success.operands[0].imm == other.operands[0].imm < end,
            "未确认Hibern8成功分支跳过主机重置")
    resume, = table.get_symbol_by_name("ufshcd_wl_resume")
    call, = [a for a, name in refs.items() if name == "__ufshcd_wl_resume"
             and resume["st_value"] <= a < resume["st_value"] + resume["st_size"]]
    setup, system, invoke = decoder.disasm(elf.get_section(text).data()[call - 8:call + 4], call - 8)
    require(setup.mnemonic == "add" and setup.op_str.startswith("x0, x23, ")
            and setup.operands[2].type == ARM64_OP_IMM and not setup.operands[2].shift.value
            and system.mnemonic == "mov" and system.op_str == "w1, #1" and invoke.mnemonic == "bl",
            "设备逻辑单元的主机参数变化")
    return {
        "callbacks": callbacks,
        "hostdata_offset": setup.operands[2].imm,
        "link_state_offset": save.operands[1].mem.disp,
        "direct_calls": edges,
        "hibern8_success_skips_reset": True,
        "link_off_calls_reset": True,
    }


def verify_host(elf: ELFFile, refs: dict[int, str], decoder: Cs) -> dict:
    """核实厂商主机分配函数把本模块内的模板传给SCSI核心。

    :param elf: 原厂模块ELF。
    :param refs: 跳转和调用重定位。
    :param decoder: ARM64指令解码器。
    :return: 厂商请求的私有空间和SCSI模板大小。
    """
    text = elf.get_section_index(".text")
    relocations, = [section for section in elf.iter_sections()
                    if isinstance(section, RelocationSection) and section["sh_info"] == text]
    symbols = elf.get_section(relocations["sh_link"])
    template, = symbols.get_symbol_by_name("ufshcd_driver_template")
    alloc, = symbols.get_symbol_by_name("ufshcd_alloc_host")
    require(alloc["st_shndx"] == text and template["st_info"]["type"] == "STT_OBJECT"
            and isinstance(template["st_shndx"], int)
            and template["st_info"]["bind"] == "STB_LOCAL", "无法核实主机模板归属")
    start = alloc["st_value"]
    end = start + alloc["st_size"]
    call, = [a for a, target in refs.items() if start <= a < end and target == "scsi_host_alloc"]
    require(start <= call - 12, "主机分配调用缺少参数准备指令")
    operands = {r["r_offset"]: r for r in relocations.iter_relocations()
                if r["r_offset"] in (call - 12, call - 8)}
    for address, kind in ((call - 12, "R_AARCH64_ADR_PREL_PG_HI21"),
                          (call - 8, "R_AARCH64_ADD_ABS_LO12_NC")):
        ref = operands[address]
        base = symbols.get_symbol(ref["r_info_sym"])
        require(ref["r_info_type"] == RELOC[kind]
                and base["st_shndx"] == template["st_shndx"]
                and base["st_value"] + ref["r_addend"] == template["st_value"],
                "主机分配使用的模板与模块内定义不符")
    code = elf.get_section(text).data()[call - 12:call + 4]
    page, add, size, invoke = decoder.disasm(code, call - 12)
    require(page.mnemonic == "adrp" and page.op_str.startswith("x0, ")
            and add.mnemonic == "add" and add.op_str.startswith("x0, x0, ")
            and size.mnemonic == "mov" and size.op_str.startswith("w1, ")
            and size.operands[1].type == ARM64_OP_IMM and size.operands[1].imm > 0
            and invoke.mnemonic == "bl", "无法核实主机模板传参")
    return {"host_private_bytes": size.operands[1].imm, "template_bytes": template["st_size"]}


def inspect(elf: ELFFile) -> dict:
    """检查本机编译版本的错误比较与两条路径的汇合位置。

    :param elf: 已解压的原厂UFS驱动。
    :return: 可复核的分支证据和调用方。
    """
    require(elf["e_machine"] == "EM_AARCH64" and elf["e_type"] == "ET_REL"
            and elf.little_endian and elf.elfclass == 64, "仅检查小端ARM64模块")
    refs = calls(elf)
    table = elf.get_section_by_name(".symtab")
    index = elf.get_section_index(".text")
    functions = [s for s in table.iter_symbols()
                 if s["st_info"]["type"] == "STT_FUNC"
                 and s["st_shndx"] == index]
    candidates = [s for s in functions if s.name == ENABLE]
    require(len(candidates) == 1, "需要包含唯一ufshcd_crypto_enable的原厂模块")
    enable = candidates[0]
    start = enable["st_value"]
    end = start + enable["st_size"]
    code = elf.get_section_by_name(".text").data()[start:end]
    decoder = Cs(CS_ARCH_ARM64, CS_MODE_LITTLE_ENDIAN)
    decoder.detail = True
    allocation = verify_host(elf, refs, decoder)
    ops = {i.address: i for i in decoder.disasm(code, start)}
    hook, = [a for a in ops if refs.get(a) == HOOK]
    common, = [a for a in ops if refs.get(a) == COMMON]
    initial, write = ops[common - 20], ops[common - 16]
    require(initial.mnemonic == "mov" and initial.op_str == "w8, #-0x5f"
            and write.mnemonic == "str" and write.op_str == "w8, [sp, #4]"
            and ops[common - 12].mnemonic == "nop", "无法核实回调初始状态")
    block = [ops[hook + n * 4] for n in range(5)]
    require([i.mnemonic for i in block] == ["bl", "ldr", "cmn", "b.eq", "b"],
            "回调返回分支与已验证的版本不同")
    _, load, compare, equal, other = block
    offset, add = ops[common - 8], ops[common - 4]
    require(offset.mnemonic == "mov" and offset.op_str.startswith("w8, ")
            and offset.operands[1].type == ARM64_OP_IMM and offset.operands[1].imm > 0
            and add.mnemonic == "add" and add.op_str == "x0, x19, x8"
            and ops[hook - 4].mnemonic == "mov" and ops[hook - 4].op_str == "x1, x19",
            "无法确认重编程接口的主机和加密配置参数")
    require(ops[hook - 12].op_str == "x2, sp, #4"
            and ops[hook - 12].mnemonic == "add"
            and load.op_str == "w8, [sp, #4]"
            and compare.operands[0].reg == load.operands[0].reg
            and compare.operands[1].type == ARM64_OP_IMM
            and compare.operands[1].imm == errno.EOPNOTSUPP
            and not compare.operands[1].shift.value,
            "无法确认错误值来源或比较条件")
    require(equal.operands[0].imm == common - 8
            and [ops[common + n].mnemonic for n in (-8, -4, 0)] == ["mov", "add", "bl"]
            and other.operands[0].imm == common + 4
            and ops[common + 4].op_str == "w8, [x19, #0xd0]"
            and ops[common + 4].mnemonic == "ldrb"
            and ops[common + 8].mnemonic == "tst"
            and ops[common + 8].op_str == "w8, #2"
            and ops[common + 12].op_str == "w0, eq"
            and ops[common + 12].mnemonic == "cset",
            "无法确认回调和通用路径汇合")
    callers = {name: sorted({s.name for a, target in refs.items() if target == name
                             for s in functions if s["st_value"] <= a
                             < s["st_value"] + s["st_size"]})
               for name in (ENABLE, "ufshcd_hba_enable", "ufshcd_alloc_host",
                            "ufshcd_pltfrm_init", "ufshcd_init")}
    require("ufs_qcom_probe" in callers["ufshcd_pltfrm_init"]
            and "ufshcd_pltfrm_init" in callers["ufshcd_alloc_host"]
            and "ufshcd_pltfrm_init" in callers["ufshcd_init"]
            and "ufshcd_init" in callers["ufshcd_hba_enable"]
            and "ufshcd_hba_enable" in callers[ENABLE],
            "厂商控制器初始化调用关系变化")
    return {
        "callers": callers,
        "restore": verify_restore(elf, refs, decoder),
        "local_host_template": True,
        "allocation": allocation,
        "crypto_profile_offset": offset.operands[1].imm,
        "initial_status": -errno.EOPNOTSUPP,
        "common_path_on": -errno.EOPNOTSUPP,
        "other_results_join_after_common_call": True,
        "evidence": [f"{a:#x} {ops[a].mnemonic} {refs.get(a, ops[a].op_str)}"
                     for a in sorted(ops) if hook - 12 <= a <= hook + 16
                     or common - 20 <= a <= common + 12],
    }


def main() -> None:
    """输出静态证据，不判断设备是否已授权。

    :return: 通过时输出JSON，无法识别时退出。
    """
    parser = argparse.ArgumentParser(description="核对原厂UFS钩子的分支语义")
    parser.add_argument("module", type=Path)
    args = parser.parse_args()
    with args.module.open("rb") as stream:
        print(json.dumps(inspect(ELFFile(stream)), indent=2))


if __name__ == "__main__":
    main()
