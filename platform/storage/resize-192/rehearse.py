# 用本机分区表备份演练两次分区边界变更和回退，不打开任何设备节点。
# 项目：小米平板8 Pro双系统维护
# 文件：rehearse.py
# 作者：Codex
# 日期：2026-12-27

import json
import os
import subprocess
import tempfile
from pathlib import Path
from typing import Any

PRIVATE = Path(__file__).resolve().parent / "private"
SECTOR = 4096
TOTAL = 124552192
GIB = 1024**3 // SECTOR
SHIFT = 64 * GIB
OLD = {
    34: ("userdata", 3632128, 53679616),
    35: ("sunuefi_esp", 57311744, 131072),
    36: ("sunuefi_root", 57442816, 256 * GIB),
}


def demand(condition: bool, message: str) -> None:
    """条件不满足时立刻停止。

    :param condition: 需要成立的条件。
    :param message: 失败原因。
    :raises ValueError: 输入数据或演练结果与实机记录不符。
    """
    if not condition:
        raise ValueError(message)


def read_table(image: Path) -> dict[str, Any]:
    """通过sfdisk校验演练文件并取得分区信息。

    :param image: 临时普通文件。
    :returns: 分区表的结构化数据。
    """
    base = ["sfdisk", "--sector-size", str(SECTOR)]
    subprocess.run([*base, "--verify", image], check=True, stdout=subprocess.DEVNULL)
    return json.loads(subprocess.check_output([*base, "--json", image]))["partitiontable"]


def normalize(table: dict[str, Any]) -> dict[str, Any]:
    """去除因磁盘映像文件名而改变的设备路径，保留全部其他字段。

    :param table: sfdisk分区表数据。
    :returns: 不含设备路径的分区表。
    """
    return {
        **{k: v for k, v in table.items() if k not in ("device", "partitions")},
        "partitions": [
            {k: v for k, v in part.items() if k != "node"}
            for part in table["partitions"]
        ],
    }


def restore(image: Path) -> None:
    """将原始首尾扇区放回演练文件。

    :param image: 仅在新建的临时目录内生成的稀疏磁盘映像。
    """
    with image.open("r+b") as out:
        for name, offset, count in (("first6.raw", 0, 6), ("last5.raw", TOTAL - 5, 5)):
            data = (PRIVATE / name).read_bytes()
            demand(len(data) == count * SECTOR, f"{name}长度错误")
            out.seek(offset * SECTOR)
            out.write(data)


def main() -> None:
    """用磁盘副本检查边界、标识、对齐和回退。

    :raises ValueError: 备份、演练布局或回退结果不满足要求。
    """
    demand(os.geteuid() != 0, "演练只能以普通用户运行")
    expected = normalize(json.loads((PRIVATE / "disk.json").read_bytes())["partitiontable"])
    parts = expected["partitions"]
    demand(expected["label"] == "gpt" and expected["sectorsize"] == SECTOR, "磁盘格式不符")
    demand((expected["firstlba"], expected["lastlba"], len(parts)) == (6, TOTAL - 6, 36),
           "磁盘边界或分区数量不符")
    for n, values in OLD.items():
        part = parts[n - 1]
        demand((part["name"], part["start"], part["size"]) == values, f"分区{n}不符")
    demand(OLD[36][1] + 60 * GIB < OLD[35][1] + SHIFT, "临时根文件系统与新EFI重叠")
    with tempfile.TemporaryDirectory(dir=PRIVATE) as temp:
        image = Path(temp) / "layout.raw"
        with image.open("xb") as out:
            out.truncate(TOTAL * SECTOR)
        restore(image)
        original = normalize(read_table(image))
        demand(original == expected, "原始扇区与结构化备份不一致")
        for n, start, size in (
            (36, OLD[36][1] + SHIFT, 192 * GIB),
            (35, OLD[35][1] + SHIFT, OLD[35][2]),
            (34, OLD[34][1], OLD[34][2] + SHIFT),
        ):
            subprocess.run(
                ["sfdisk", "--quiet", "--sector-size", str(SECTOR), "--no-reread",
                 "--no-tell-kernel", "--wipe", "never", "--wipe-partitions", "never",
                 "-N", str(n), image],
                input=f"start={start}, size={size}\n", text=True, check=True,
            )
            parts[n - 1].update(start=start, size=size)
            demand(normalize(read_table(image)) == expected, "分区标识、边界或属性意外改变")
            print(f"{n} {parts[n-1]['name']} [{start}, {start+size}) {size*SECTOR}字节")
        for left, right in zip(parts[-3:-1], parts[-2:], strict=True):
            demand(left["start"] + left["size"] == right["start"], "目标分区不相邻")
        demand(parts[-1]["start"] + parts[-1]["size"] == 124551680, "末端边界变化")
        restore(image)
        demand(normalize(read_table(image)) == original, "映像回退失败")
        print("GPT演练通过，已在映像中恢复原布局。")


if __name__ == "__main__":
    main()
