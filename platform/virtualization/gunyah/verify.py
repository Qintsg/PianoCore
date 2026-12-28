# 描述：用本机GunyahVM读取内存中的合并结果，不导出资源编号。
# 项目：Piano Gunyah
# 文件：verify.py
# 作者：Codex
# 日期：2026-12-27
import ctypes as ct
import sys
from pathlib import Path

from gunyahvm.host import firmware_from_nodes, parse_fdt


def merge(source: bytes, base: bytes, error: bytes | None = None) -> bytes:
    """调用EFI与主机共用的设备树传递函数。

    :param source: 含引导程序提供的资源的原始设备树。
    :param base: Linux设备树。
    :param error: 应当拒绝的输入所对应的错误原因。
    :returns: 只驻留于内存的输出。
    """
    transfer = ct.CDLL(sys.argv[3]).piano_transfer
    transfer.argtypes = [ct.c_void_p, ct.c_size_t] * 3
    transfer.restype = ct.c_char_p
    result = ct.create_string_buffer(len(base) + 8192)
    found = transfer(source, len(source), base, len(base), result, len(result))
    if found != error:
        raise ValueError(f"预期{error!r}，收到{found!r}")
    if error and any(result.raw):
        raise ValueError("拒绝输入后仍然写入了目标缓冲区")
    return result.raw


def verify(inputs: Path, sample: Path) -> None:
    """检查实际设备树及GunyahVM的判定。

    :param inputs: 本机设备树所在目录。
    :param sample: SunUEFI收录的Piano原厂设备树。
    :returns: 无。
    """
    base = (inputs / "piano.dtb").read_bytes()
    live = (inputs / "live.dtb").read_bytes()
    vendor = (inputs / "a/dtb").read_bytes()
    source = sample.read_bytes()
    original = firmware_from_nodes(parse_fdt(source), "Piano ABL").require()
    live_nodes = parse_fdt(live)
    if "/hypervisor" in live_nodes:
        # 已经由EFI交接资源的内核只测试读取和拒绝重复交接。
        firmware_from_nodes(live_nodes, "Piano current Linux").require()
        merge(source, live, b"Linux DTB already provides a hypervisor or RM")
        targets = (base,)
    else:
        targets = (base, live)
    for target in targets:
        output = merge(source, target)
        nodes = parse_fdt(output)
        result = firmware_from_nodes(nodes, "Piano Linux").require()
        if (result.vmids != original.vmids or result.interrupts != original.interrupts
                or result.capability_ids != original.capability_ids
                or len(result.capability_ids) != 1
                or "xiaomi,piano" not in result.compatible):
            raise ValueError("GunyahVM读取的资源与输入不一致")
        extra = {k for k in nodes if k == "/hypervisor" or k.startswith("/hypervisor/")}
        if len(extra) != 3 or {k: v for k, v in nodes.items() if k not in extra} != parse_fdt(target):
            raise ValueError("Linux设备树的其他节点发生变化")
        for name in result.capability_ids:
            if nodes[name]["interrupt-parent"] != nodes["/"]["interrupt-parent"]:
                raise ValueError("中断控制器引用不一致")
        merge(source, output, b"Linux DTB already provides a hypervisor or RM")
        merge(vendor, target, b"ABL Gunyah bus missing or invalid")
        merge(base, target, b"Invalid Qualcomm Sun ABL DTB")
    print("EFI卷和运行时设备树通过GunyahVM读取与交接检查")


if __name__ == "__main__":
    verify(Path(sys.argv[1]), Path(sys.argv[2]))
