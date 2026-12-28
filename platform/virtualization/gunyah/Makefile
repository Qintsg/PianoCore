# 描述：在ARM64主机上构建独立的EFI程序及同源的设备树检查库。
# 项目：Piano Gunyah
# 文件：Makefile
# 作者：Codex
# 日期：2026-12-27
SHELL := /bin/bash
.DELETE_ON_ERROR:
WORK ?= private/build
PREFIX ?= $(WORK)/pkg/usr
FDT := $(WORK)/dtc/libfdt
PIANO := $(WORK)/uefi/uefi/pianoPkg/Library/MemorySerialPortLib
OUT := private
OBJ := $(OUT)/obj
FLAGS := -O2 -Wall -Wextra -Werror -fno-strict-aliasing -fPIC -I$(FDT)
EFI := $(FLAGS) -ffreestanding -fno-stack-protector -fshort-wchar \
       -fno-asynchronous-unwind-tables -fno-unwind-tables -fvisibility=hidden \
       -fno-builtin -ffunction-sections -fdata-sections -mstrict-align \
       -mgeneral-regs-only -mno-outline-atomics -I$(PREFIX)/include/efi \
       -I$(PREFIX)/include/efi/aarch64 -I$(PIANO)
LIB := $(PREFIX)/lib
PARTS := fdt fdt_ro fdt_rw fdt_wip fdt_check fdt_strerror fdt_addresses
OBJS := $(OBJ)/loader.o $(OBJ)/transfer.o $(addprefix $(OBJ)/,$(addsuffix .o,$(PARTS)))

.PHONY: all test
all: $(OUT)/PianoGunyah.efi $(OBJ)/transfer.so

$(OBJ):
	mkdir -p -m 700 $@

$(OBJ)/transfer.so: transfer.c transfer.h $(addprefix $(FDT)/,$(addsuffix .c,$(PARTS))) | $(OBJ)
	$(CC) $(FLAGS) -shared -Wl,--no-undefined -o $@ $(filter %.c,$^)

$(OBJ)/%.o: $(FDT)/%.c | $(OBJ)
	$(CC) $(EFI) -MMD -MP -c $< -o $@

$(OBJ)/%.o: %.c transfer.h | $(OBJ)
	$(CC) $(EFI) -MMD -MP -c $< -o $@

$(OBJ)/app.so: $(OBJS) symbols.lds
	$(CC) -nostdlib -shared -Bsymbolic -znocombreloc -z notext \
	    -Wl,--no-undefined,--gc-sections,--version-script=symbols.lds \
	    -T $(LIB)/elf_aarch64_efi.lds $(LIB)/crt0-efi-aarch64.o \
	    $(OBJS) -L$(LIB) -lefi -lgnuefi $(LIB)/aarch64-linux-musl/libc.a -o $@
	test -z "$$(nm -u $@)"
	readelf -Wr $@ | awk '/R_AARCH64_/ && $$3 != "R_AARCH64_RELATIVE" {print; exit 1}'

$(OUT)/PianoGunyah.efi: $(OBJ)/app.so
	aarch64-linux-gnu-objcopy -S -j .text -j .sdata -j .data -j .rodata \
	    -j .dynamic -j .dynsym -j .dynstr -j '.rel*' \
	    -O pei-aarch64-little --subsystem=10 $< $@
	objdump -p $@ | grep -F '(EFI application)'

test: all
	test -n "$(INPUT)"
	PYTHONPATH=/usr/lib/gunyahvm/python /usr/bin/python3 verify.py "$(INPUT)" "$(WORK)/vendor.dtb" "$(OBJ)/transfer.so"

-include $(OBJS:.o=.d)
