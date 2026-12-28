# /// script
# requires-python = ">=3.11"
# dependencies = ["asn1crypto==1.5.1", "pyelftools==0.33"]
# ///
# SPDX-License-Identifier: MIT
# 项目 PianoCore
# 文件 check-signatures.py
# 作者 Codex
# 日期 2026-12-28
# 仅用给定内核的模块签名证书验证system_dlkm副本。不会加载或修改模块。

import argparse
import json
import subprocess
import tempfile
from pathlib import Path

from asn1crypto import cms, pem, x509
from kernel_elf import kernel_elf, linker_data

ACK = "68323fb3917dc7f98c929075e8833fb9c2e605b5"


def module_certificate(kernel: Path) -> bytes:
    """按certs/system_certificates.S的边界读取模块签名专用证书。

    :param kernel: 还原的启动内核ELF或本次构建的vmlinux。
    :return: 单张PEM公钥证书，不使用系统的其他信任来源。
    """
    with kernel.open("rb") as stream:
        der = linker_data(kernel_elf(stream), "__module_cert_start", "__module_cert_end",
                          {".kernel", ".init.data"})
    cert = x509.Certificate.load(der, strict=True)
    # Android通用内核的certs/default_x509.genkey只声明数字签名用途。
    if (cert.ca or cert.key_usage_value is None
            or cert.key_usage_value.native != {"digital_signature"}
            or cert.extended_key_usage_value is not None):
        raise ValueError("证书用途与本次核对的内核模块专用证书不一致")
    return pem.armor("CERTIFICATE", der)


def check_module(module: Path, extractor: Path, certificate: Path) -> None:
    """用内核原版脚本分离签名，再按内核模块的用途核对CMS内容。

    :param module: 单个未压缩的系统模块。
    :param extractor: 固定ACK提交中的签名提取脚本。
    :param certificate: 从目标内核内置区段读取的唯一证书。
    :return: 签名、证书、用途或数据不匹配时立即退出。
    """
    if not module.is_file() or module.is_symlink():
        raise ValueError("系统模块必须是普通文件")
    data = certificate.parent / "module"
    signature = certificate.parent / "signature"
    for option, path in (("-0", data), ("-s", signature)):
        with path.open("wb") as output:
            subprocess.run(["perl", extractor, option, module], check=True,
                           stdout=output, stderr=subprocess.DEVNULL)
    # 参照crypto/asymmetric_keys/pkcs7_verify.c的VERIFYING_MODULE_SIGNATURE。
    envelope = cms.ContentInfo.load(signature.read_bytes(), strict=True)
    if envelope["content_type"].native != "signed_data":
        raise ValueError("模块缺少CMS签名")
    signed = envelope["content"]
    content = signed["encap_content_info"]
    signer, = signed["signer_infos"]
    if (content["content_type"].native != "data" or content["content"].native is not None
            or signer["signed_attrs"].native is not None
            or signer["digest_algorithm"]["algorithm"].native != "sha256"):
        raise ValueError("需要与本机系统模块相同的SHA-256分离签名格式")
    # 用途已按Linux模块规则单独检查。固定签名者和信任根，保留证书链、有效期与签名验证。
    result = subprocess.run([
        "openssl", "cms", "-verify", "-binary", "-verify_retcode", "-nointern",
        "-inform", "DER", "-in", signature, "-content", data, "-certfile", certificate,
        "-CAfile", certificate, "-no-CApath", "-no-CAstore", "-check_ss_sig", "-purpose", "any",
    ], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if result.returncode:
        raise SystemExit(f"OpenSSL未能用内核内置模块证书验证 {module.name}，退出码 {result.returncode}")


def main() -> None:
    """检查同一目录下每个系统模块，失败时不输出成功报告。

    :return: 全部通过时报告数量和文件名。
    """
    parser = argparse.ArgumentParser(description="离线验证内核与系统模块签名的配套关系")
    parser.add_argument("kernel", type=Path, help="内核ELF")
    parser.add_argument("system", type=Path, help="system_dlkm中的单个内核版本目录")
    parser.add_argument("--ack", type=Path, required=True, help="含固定ACK提交的Git仓库")
    args = parser.parse_args()
    modules = sorted(args.system.resolve(strict=True).rglob("*.ko"))
    names = sorted(m.name for m in modules)
    if not names or len(names) != len(set(names)):
        raise ValueError("需要非空且名称唯一的系统模块集合")
    with tempfile.TemporaryDirectory() as directory:
        extractor = Path(directory, "extract-module-sig.pl")
        extractor.write_bytes(subprocess.check_output([
            "git", "--no-replace-objects", "-C", args.ack.resolve(strict=True),
            "show", f"{ACK}:scripts/extract-module-sig.pl",
        ]))
        certificate = Path(directory, "module.pem")
        certificate.write_bytes(module_certificate(args.kernel.resolve(strict=True)))
        for module in modules:
            check_module(module, extractor, certificate)
    print(json.dumps({"verified": len(names), "modules": names}, indent=2))


if __name__ == "__main__":
    main()
