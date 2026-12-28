# /// script
# requires-python = ">=3.11"
# dependencies = ["pyelftools==0.33", "capstone==5.0.6"]
# ///
# 项目 PianoSwitch
# 文件 audit-ufs-hook.py
# 作者 Codex
# 日期 2026-12-28
# 只读核对原厂ARM64模块的UFS钩子返回分支，不执行模块。

import argparse
import errno
import json
from pathlib import Path

from capstone import Cs, CS_ARCH_ARM64, CS_MODE_LITTLE_ENDIAN
from capstone.arm64 import ARM64_OP_IMM
from elftools.elf.elffile import ELFFile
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
    return {r["r_offset"]: symbols.get_symbol(r["r_info_sym"]).name
            for r in rel.iter_relocations() if r["r_info_type"] in (282, 283)}


def inspect(elf: ELFFile) -> dict:
    """检查本机编译版本的错误比较与两条路径的汇合位置。

    :param elf: 已解压的原厂UFS驱动。
    :return: 可复核的分支证据和调用方。
    """
    require(elf["e_machine"] == "EM_AARCH64" and elf["e_type"] == "ET_REL"
            and elf.little_endian, "仅检查小端ARM64模块")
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
    ops = {i.address: i for i in decoder.disasm(code, start)}
    hook, = [a for a in ops if refs.get(a) == HOOK]
    common, = [a for a in ops if refs.get(a) == COMMON]
    block = [ops[hook + n * 4] for n in range(5)]
    require([i.mnemonic for i in block] == ["bl", "ldr", "cmn", "b.eq", "b"],
            "回调返回分支与已验证的版本不同")
    _, load, compare, equal, other = block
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
               for name in (ENABLE, "ufshcd_hba_enable")}
    return {
        "callers": callers,
        "common_path_on": -errno.EOPNOTSUPP,
        "other_results_join_after_common_call": True,
        "evidence": [f"{a:#x} {ops[a].mnemonic} {refs.get(a, ops[a].op_str)}"
                     for a in sorted(ops) if hook - 12 <= a <= hook + 16
                     or common - 8 <= a <= common + 12],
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
