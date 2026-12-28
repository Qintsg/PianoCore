/*
 * 描述：使用libfdt将本次启动的Gunyah资源传入独立的Linux设备树副本。
 * 项目：Piano Gunyah
 * 文件：transfer.c
 * 作者：Codex
 * 日期：2026-12-27
 */
#include <libfdt.h>
#include "transfer.h"

static bool enabled(const void *dt, int node)
{
    int len;
    if (node < 0)
        return false;
    const char *s = fdt_getprop(dt, node, "status", &len);
    return (!s && len == -FDT_ERR_NOTFOUND) ||
           (s && ((len == 5 && !memcmp(s, "okay", 5)) ||
                  (len == 3 && !memcmp(s, "ok", 3))));
}

static bool matches(const void *dt, int node, const char *name)
{
    return enabled(dt, node) && !fdt_node_check_compatible(dt, node, name);
}

static const fdt32_t *cells(const void *dt, int node, const char *key, int count)
{
    int len;
    const fdt32_t *p = fdt_getprop(dt, node, key, &len);
    return len == (int)sizeof(*p) * count ? p : NULL;
}

/* 只接收直接指向三单元GICv3的SPI。两棵树中的phandle分别解析。 */
static const fdt32_t *gic(const void *dt, int node)
{
    for (; node >= 0; node = fdt_parent_offset(dt, node)) {
        if (fdt_getprop(dt, node, "interrupt-map", NULL))
            return NULL;
        if (!fdt_getprop(dt, node, "interrupt-parent", NULL))
            continue;
        const fdt32_t *handle = cells(dt, node, "interrupt-parent", 1);
        if (!handle)
            return NULL;
        int target = fdt_node_offset_by_phandle(dt, fdt32_ld(handle));
        if (!matches(dt, target, "arm,gic-v3") ||
            !fdt_getprop(dt, target, "interrupt-controller", NULL))
            return NULL;
        const fdt32_t *n = cells(dt, target, "#interrupt-cells", 1);
        return n && fdt32_ld(n) == 3 ? handle : NULL;
    }
    return NULL;
}

static bool valid_spi(const fdt32_t *spec)
{
    uint32_t flags = fdt32_ld(spec + 2);
    return fdt32_ld(spec) == 0 && fdt32_ld(spec + 1) < 988 &&
           (flags == 1 || flags == 4);
}

#define CHECK(expr) do { int rc = (expr); if (rc < 0) return fdt_strerror(rc); } while (0)

const char *piano_transfer(const void *abl, size_t available,
                           const void *linux_dtb, size_t size,
                           void *result, size_t capacity)
{
    if (size > PIANO_BASE_LIMIT || capacity < size + PIANO_SPACE ||
        capacity > PIANO_BASE_LIMIT + PIANO_SPACE ||
        fdt_check_full(linux_dtb, size) ||
        !matches(linux_dtb, 0, "xiaomi,piano") ||
        !matches(linux_dtb, 0, "qcom,sm8750"))
        return "Invalid Piano Linux DTB";
    if (fdt_path_offset(linux_dtb, "/hypervisor") != -FDT_ERR_NOTFOUND ||
        fdt_node_offset_by_compatible(linux_dtb, -1, "gunyah-resource-manager")
            != -FDT_ERR_NOTFOUND)
        return "Linux DTB already provides a hypervisor or RM";
    const fdt32_t *parent = gic(linux_dtb, 0);
    if (!parent)
        return "Linux GICv3 parent unavailable";
    if (available > PIANO_ABL_LIMIT || fdt_check_full(abl, available) ||
        !matches(abl, 0, "qcom,sun"))
        return "Invalid Qualcomm Sun ABL DTB";
    int hv = fdt_path_offset(abl, "/hypervisor");
    if (!matches(abl, hv, "qcom,gunyah-hypervisor") ||
        fdt_address_cells(abl, hv) != 2 || fdt_size_cells(abl, hv) != 0)
        return "ABL Gunyah bus missing or invalid";
    int vm = fdt_subnode_offset(abl, hv, "qcom,gunyah-vm");
    if (!matches(abl, vm, "qcom,gunyah-vm-id"))
        return "ABL VM identity missing";
    const fdt32_t *id = cells(abl, vm, "qcom,vmid", 1);
    if (!id || fdt32_ld(id) != 3)
        return "Unexpected Piano host VMID";

    int rm = -1, node;
    fdt_for_each_subnode(node, abl, hv) {
        if (fdt_node_check_compatible(abl, node, "gunyah-resource-manager"))
            continue;
        if (rm >= 0)
            return "Ambiguous RM";
        rm = node;
    }
    if (node != -FDT_ERR_NOTFOUND || !enabled(abl, rm))
        return "Missing or disabled ABL RM";
    const fdt32_t *reg = cells(abl, rm, "reg", 4);
    const fdt32_t *irq = cells(abl, rm, "interrupts", 6);
    if (!reg || !memcmp(reg, reg + 2, 8) ||
        (reg[0] == UINT32_MAX && reg[1] == UINT32_MAX) ||
        (reg[2] == UINT32_MAX && reg[3] == UINT32_MAX))
        return "Invalid RM queues";
    if (!irq || !valid_spi(irq) || !valid_spi(irq + 3) ||
        irq[1] == irq[4] || !gic(abl, rm) ||
        fdt_getprop(abl, rm, "interrupts-extended", NULL))
        return "Invalid RM interrupts";
    int len;
    const char *name = fdt_get_name(abl, rm, &len);
    if (!name || len < 1 || len > 96 || memchr(name, '/', len) ||
        !strcmp(name, "qcom,gunyah-vm"))
        return "Invalid RM node name";

    /* 在全部检查通过后才写入输出缓冲区。保留Linux自身的引导参数和内存布局。 */
    CHECK(fdt_open_into(linux_dtb, result, (int)capacity));
    hv = fdt_add_subnode(result, 0, "hypervisor");
    CHECK(hv);
    CHECK(fdt_setprop_string(result, hv, "compatible", "qcom,gunyah-hypervisor"));
    CHECK(fdt_setprop_u32(result, hv, "#address-cells", 2));
    CHECK(fdt_setprop_u32(result, hv, "#size-cells", 0));
    vm = fdt_add_subnode(result, hv, "qcom,gunyah-vm");
    CHECK(vm);
    CHECK(fdt_setprop_string(result, vm, "compatible", "qcom,gunyah-vm-id"));
    CHECK(fdt_setprop(result, vm, "qcom,vmid", id, 4));
    rm = fdt_add_subnode(result, hv, name);
    CHECK(rm);
    CHECK(fdt_setprop_string(result, rm, "compatible", "gunyah-resource-manager"));
    CHECK(fdt_setprop(result, rm, "reg", reg, 16));
    CHECK(fdt_setprop(result, rm, "interrupts", irq, 24));
    CHECK(fdt_setprop(result, rm, "interrupt-parent", parent, 4));
    CHECK(fdt_setprop_string(result, rm, "status", "okay"));
    CHECK(fdt_pack(result));
    CHECK(fdt_check_full(result, capacity));
    return NULL;
}
