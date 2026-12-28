# /// script
# requires-python = ">=3.11"
# dependencies = ["pyelftools==0.33"]
# ///
# 项目 PianoSwitch
# 文件 audit-s2d.py
# 作者 Codex
# 日期 2026-12-28
# 在原厂镜像副本中查找公开安全休眠实现的名称和内核接口。

import argparse
import json
import os
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

from elftools.elf.elffile import ELFFile

NAMES = ("secs2d", "qcom_secure_hibernation", "android_vh_encrypt_page",
         "android_vh_init_aes_encrypt", "android_vh_skip_swap_map_write",
         "android_vh_post_image_save")


def scan(paths: list[Path], markers: tuple[str, ...]) -> list[str]:
    """使用GNU strings检查可见名称，不保存镜像内容。

    :param paths: 普通文件清单。
    :param markers: 需要确认的标记。
    :return: 匹配的标记列表。
    """
    hits: set[str] = set()
    for encoding in ("s", "l"):
        with subprocess.Popen(["strings", "-a", "-e", encoding, "--", *paths],
                              stdout=subprocess.PIPE) as proc:
            assert proc.stdout is not None
            for line in proc.stdout:
                lower = line.lower()
                hits.update(word for word in markers if word.encode() in lower)
            if proc.wait():
                raise RuntimeError("strings读取失败")
    return sorted(hits)


def volume(image: Path) -> dict:
    """读取本机单个加载段内的UEFI固件卷。

    :param image: 可信的A槽固件副本。
    :return: 解包文件数和名称匹配结果。
    """
    with TemporaryDirectory() as temp:
        payload = Path(temp) / "volume.fv"
        output = Path(temp) / "extracted"
        with image.open("rb") as stream:
            segment, = ELFFile(stream).iter_segments(type="PT_LOAD")
            payload.write_bytes(segment.data())
        subprocess.run(["7z", "x", "-o" + str(output), payload],
                       stdout=subprocess.DEVNULL, check=True)
        files = [p for p in output.rglob("*") if p.is_file()]
        if not files or any(not p.resolve().is_relative_to(output) for p in files):
            raise ValueError(image)
        return {"files": len(files), "markers": scan(files, NAMES + ("hibernat", "swsusp"))}


def main() -> None:
    """只接受离线副本，输出静态检查结果。

    :return: JSON报告写入标准输出。
    """
    parser = argparse.ArgumentParser(description="检查A槽安全休眠标记")
    parser.add_argument("directory", type=Path)
    root = parser.parse_args().directory.resolve(strict=True)
    images = {n: root / (n + "_a.img") for n in ("abl", "uefi", "imagefv", "modem")}
    kernel = root / "boot/kernel"
    modules = list((root / "lib/modules").glob("*.ko"))
    if os.geteuid() == 0 or not modules or not all(
        p.is_file() and p.resolve().is_relative_to(root)
        for p in [*images.values(), kernel, *modules]
    ):
        raise ValueError("请以普通用户提供完整镜像副本和解包目录")
    listing = subprocess.check_output(["mdir", "-i", images["modem"], "-b", "-/", "::"])
    print(json.dumps({
        "volumes": {n: volume(images[n]) for n in ("abl", "uefi", "imagefv")},
        "modem_name_contains_secs2d": b"secs2d" in listing.lower(),
        "kernel": scan([kernel], NAMES + ("nohibernate_setup", "swsusp_check")),
        "modules": len(modules),
        "module_markers": scan(modules, NAMES),
    }, indent=2))


if __name__ == "__main__":
    main()
