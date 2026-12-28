/*
 * 描述：从Piano选择器的本次交接中取出设备树，向Linux EFI入口传入合并结果。
 * 项目：Piano Gunyah
 * 文件：loader.c
 * 作者：Codex
 * 日期：2026-12-27
 */
#include <efi.h>
#include <efilib.h>
#include <libfdt.h>
#include "PianoLog.h"
#include "transfer.h"

/* 对应当前Piano MemoryMapLib中的Kernel区域。 */
#define KERNEL_START 0xA8000000ULL
#define KERNEL_END   0xB8000000ULL

static EFI_GUID dt_guid = EFI_DTB_TABLE_GUID;
static EFI_GUID lf2_guid = {
    0x4006c0c1, 0xfcb3, 0x403e, {0x99, 0x6d, 0x4a, 0x6c, 0x87, 0x24, 0xe0, 0x6d}
};

/* Linux EFI stub按此设备路径寻找Visor已注册的initrd。 */
static struct {
    VENDOR_DEVICE_PATH vendor;
    EFI_DEVICE_PATH end;
} initrd = {
    .vendor = {
        .Header = {MEDIA_DEVICE_PATH, MEDIA_VENDOR_DP, {sizeof(VENDOR_DEVICE_PATH), 0}},
        .Guid = {0x5568e427, 0x68fc, 0x4f3d, {0xac, 0x74, 0xca, 0x55, 0x52, 0x31, 0xcc, 0x68}}
    },
    .end = {END_DEVICE_PATH_TYPE, END_ENTIRE_DEVICE_PATH_SUBTYPE, {sizeof(EFI_DEVICE_PATH), 0}}
};

static EFI_STATUS check_visor(EFI_LOADED_IMAGE *app)
{
    const CHAR16 *cmd = app->LoadOptions;
    UINTN bytes = app->LoadOptionsSize;
    if (!app->DeviceHandle || !cmd || bytes < sizeof(L"root=PARTUUID=") ||
        bytes > 4096 || bytes % sizeof(CHAR16) || cmd[bytes / sizeof(CHAR16) - 1] ||
        StrSize(cmd) != bytes || StrnCmp(cmd, L"root=PARTUUID=", 14))
        return EFI_INVALID_PARAMETER;
    /* 直接指定dtb会覆盖配置表。拒绝重复指定initrd。 */
    for (; *cmd; ++cmd)
        if (!StrnCmp(cmd, L"dtb=", 4) || !StrnCmp(cmd, L"initrd=", 7))
            return EFI_INVALID_PARAMETER;
    EFI_DEVICE_PATH *path = &initrd.vendor.Header;
    EFI_HANDLE handle = NULL;
    EFI_STATUS status = BS->LocateDevicePath(&lf2_guid, &path, &handle);
    if (EFI_ERROR(status))
        return status;
    return handle && IsDevicePathEnd(path) ? EFI_SUCCESS : EFI_NOT_FOUND;
}

/* 只接受EFI内存图中标为保留、可读且不属于运行时服务的内存。 */
static BOOLEAN reserved(UINTN addr, UINTN bytes)
{
    UINTN count, key, stride;
    UINT32 version;
    EFI_MEMORY_DESCRIPTOR *map = LibMemoryMap(&count, &key, &stride, &version);
    if (!map)
        return FALSE;
    BOOLEAN ok = FALSE;
    EFI_MEMORY_DESCRIPTOR *p = map;
    for (UINTN i = 0; i < count; ++i, p = NextMemoryDescriptor(p, stride)) {
        if (p->Type != EfiReservedMemoryType || addr < p->PhysicalStart ||
            (p->Attribute & (EFI_MEMORY_RUNTIME | EFI_MEMORY_RP)) ||
            p->NumberOfPages > ~0ULL / EFI_PAGE_SIZE)
            continue;
        UINTN span = p->NumberOfPages * EFI_PAGE_SIZE;
        if (span >= bytes && addr - p->PhysicalStart <= span - bytes) {
            ok = TRUE;
            break;
        }
    }
    FreePool(map);
    return ok;
}

static EFI_STATUS get_abl(const VOID **tree, UINTN *size)
{
    if (!reserved(PIANO_HANDOFF_BASE, sizeof(PIANO_HANDOFF)))
        return EFI_ACCESS_DENIED;
    PIANO_HANDOFF h;
    CopyMem(&h, (VOID *)(UINTN)PIANO_HANDOFF_BASE, sizeof(h));
    if (h.Magic != PIANO_HANDOFF_MAGIC || h.Base < KERNEL_START ||
        h.Base >= KERNEL_END || h.Entry < h.Base || h.Entry >= KERNEL_END ||
        h.Fdt < KERNEL_START || h.Fdt > KERNEL_END - sizeof(struct fdt_header) ||
        h.Fdt % 8 || !reserved(h.Fdt, sizeof(struct fdt_header)))
        return EFI_COMPROMISED_DATA;
    const VOID *blob = (const VOID *)(UINTN)h.Fdt;
    if (fdt_check_header(blob))
        return EFI_COMPROMISED_DATA;
    UINTN len = fdt_totalsize(blob);
    if (len > PIANO_ABL_LIMIT || len > KERNEL_END - h.Fdt || !reserved(h.Fdt, len))
        return EFI_BAD_BUFFER_SIZE;
    *tree = blob;
    *size = len;
    return EFI_SUCCESS;
}

/* 从引导程序所在的卷读取Linux设备树，不跨卷搜索。 */
static EFI_STATUS read_base(EFI_HANDLE device, VOID **data, UINTN *bytes)
{
    EFI_FILE_HANDLE root = LibOpenRoot(device);
    if (!root)
        return EFI_NOT_FOUND;
    EFI_FILE_HANDLE file;
    EFI_STATUS status = root->Open(root, &file, L"\\EFI\\piano\\piano.dtb",
                                   EFI_FILE_MODE_READ, 0);
    root->Close(root);
    if (EFI_ERROR(status))
        return status;
    EFI_FILE_INFO *info = LibFileInfo(file);
    if (!info || info->FileSize < sizeof(struct fdt_header) ||
        info->FileSize > PIANO_BASE_LIMIT) {
        status = EFI_BAD_BUFFER_SIZE;
        goto close;
    }
    *bytes = info->FileSize;
    *data = AllocatePool(*bytes);
    if (!*data) {
        status = EFI_OUT_OF_RESOURCES;
        goto close;
    }
    status = file->Read(file, bytes, *data);
    if (!EFI_ERROR(status) && *bytes != info->FileSize)
        status = EFI_END_OF_FILE;
close:
    if (info)
        FreePool(info);
    file->Close(file);
    return status;
}

static EFI_STATUS start_linux(EFI_HANDLE self, EFI_LOADED_IMAGE *app, VOID **dt)
{
    VOID *old = NULL;
    EFI_STATUS status = LibGetSystemConfigurationTable(&dt_guid, &old);
    if (EFI_ERROR(status) && status != EFI_NOT_FOUND)
        return status;
    EFI_DEVICE_PATH *path = FileDevicePath(app->DeviceHandle, L"\\EFI\\piano\\Image");
    if (!path)
        return EFI_OUT_OF_RESOURCES;
    EFI_HANDLE image = NULL;
    status = BS->LoadImage(FALSE, self, path, NULL, 0, &image);
    if (EFI_ERROR(status)) {
        FreePool(path);
        return status;
    }
    EFI_LOADED_IMAGE *child = NULL;
    status = BS->HandleProtocol(image, &LoadedImageProtocol, (VOID **)&child);
    if (!EFI_ERROR(status)) {
        child->LoadOptions = app->LoadOptions;
        child->LoadOptionsSize = app->LoadOptionsSize;
        status = BS->InstallConfigurationTable(&dt_guid, *dt);
    }
    if (EFI_ERROR(status)) {
        BS->UnloadImage(image);
        FreePool(path);
        return status;
    }
    Print(L"Piano: Gunyah RM supplied by this boot. Starting Ubuntu.\r\n");
    status = BS->StartImage(image, NULL, NULL);
    /* 返回意味着Linux没有接管。先恢复原配置表，再交还缓冲区。 */
    EFI_STATUS restore = BS->InstallConfigurationTable(&dt_guid, old);
    FreePool(path);
    if (EFI_ERROR(restore)) {
        *dt = NULL; /* 配置表仍然引用此页。 */
        Print(L"Piano: failed to restore EFI DT table: %r\r\n", restore);
        return restore;
    }
    return EFI_ERROR(status) ? status : EFI_ABORTED;
}

EFI_STATUS EFIAPI efi_main(EFI_HANDLE self, EFI_SYSTEM_TABLE *system)
{
    InitializeLib(self, system);
    const CHAR16 *step = L"Visor options / initrd";
    EFI_LOADED_IMAGE *app = NULL;
    const VOID *abl = NULL;
    VOID *base = NULL, *result = NULL;
    UINTN available = 0, size = 0;
    EFI_STATUS status = BS->HandleProtocol(self, &LoadedImageProtocol, (VOID **)&app);
    if (EFI_ERROR(status))
        goto done;
    status = check_visor(app);
    if (EFI_ERROR(status))
        goto done;
    step = L"selector handoff / ABL DTB";
    status = get_abl(&abl, &available);
    if (EFI_ERROR(status))
        goto done;
    step = L"Linux DTB";
    status = read_base(app->DeviceHandle, &base, &size);
    if (EFI_ERROR(status))
        goto done;
    step = L"Gunyah transfer";
    result = AllocatePool(size + PIANO_SPACE);
    if (!result) {
        status = EFI_OUT_OF_RESOURCES;
        goto done;
    }
    const char *error = piano_transfer(abl, available, base, size, result, size + PIANO_SPACE);
    if (error) {
        Print(L"Piano: %a\r\n", error);
        status = EFI_COMPROMISED_DATA;
        goto done;
    }
    step = L"Linux EFI image";
    status = start_linux(self, app, &result);
done:
    if (base)
        FreePool(base);
    if (result)
        FreePool(result);
    Print(L"Piano: %s: %r. Select the original Ubuntu entry.\r\n", step, status);
    BS->Stall(4000000);
    return status;
}
