# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 kernel_elf.py
# 作者 Codex
# 日期 2026-12-28
# 通过pyelftools定位ARM64内核链接脚本中成对的边界符号。

from typing import BinaryIO

from elftools.elf.elffile import ELFFile


def kernel_elf(stream: BinaryIO) -> ELFFile:
    """检查离线内核的架构。

    :param stream: 保持打开的内核ELF文件。
    :return: 支持的ARM64内核ELF。
    """
    elf = ELFFile(stream)
    if elf["e_machine"] != "EM_AARCH64" or not elf.little_endian or elf.elfclass != 64:
        raise ValueError("只支持小端ARM64内核")
    return elf


def linker_data(elf: ELFFile, first: str, last: str, sections: set[str]) -> bytes:
    """读取同一段内两个唯一符号之间的内容。

    :param elf: 内核ELF。
    :param first: 起始符号。
    :param last: 结束符号，不包含该位置。
    :param sections: 允许的节名。
    :return: 由上下界确定的非空内容。
    """
    symbols = elf.get_section_by_name(".symtab")
    if symbols is None:
        raise ValueError("内核没有符号表")
    start, = symbols.get_symbol_by_name(first) or ()
    end, = symbols.get_symbol_by_name(last) or ()
    index = start["st_shndx"]
    if not isinstance(index, int) or end["st_shndx"] != index:
        raise ValueError(f"符号不在同一节 {first} {last}")
    section = elf.get_section(index)
    offset = start["st_value"] - section["sh_addr"]
    stop = end["st_value"] - section["sh_addr"]
    if (section.name not in sections or section["sh_type"] != "SHT_PROGBITS"
            or not 0 <= offset < stop <= section["sh_size"]):
        raise ValueError(f"内核节或边界异常 {first} {last}")
    return section.data()[offset:stop]
