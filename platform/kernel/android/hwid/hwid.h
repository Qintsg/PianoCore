/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * 项目 PianoCore
 * 文件 hwid.h
 * 作者 Codex
 * 日期 2026-12-28
 * 为小米piano分支的USB、音频、指纹和GPIO驱动声明硬件标识接口。
 */
#ifndef PIANO_MI_HWID_H
#define PIANO_MI_HWID_H

#include <linux/types.h>

#define HARDWARE_PROJECT_UNKNOWN	0
#define HARDWARE_PROJECT_O2		1
#define HARDWARE_PROJECT_O3		2
#define HARDWARE_PROJECT_O1		4
#define HARDWARE_PROJECT_O8		5
#define HARDWARE_PROJECT_O10U		7
#define HARDWARE_PROJECT_O9		8
#define HARDWARE_PROJECT_P81		9
#define HARDWARE_PROJECT_P82		10
#define HARDWARE_PROJECT_P11		11

typedef enum {
	CountryCN = 0,
	CountryGlobal = 1,
	CountryIndia = 2,
	CountryJapan = 3,
	INVALID = 4,
	CountryIDMax = 0x7fffffff
} CountryType;

const char *product_name_get(void);
uint32_t get_hw_project_adc(void);
uint32_t get_hw_build_adc(void);
uint32_t get_hw_version_platform(void);
uint32_t get_hw_id_value(void);
uint32_t get_hw_country_version(void);
uint32_t get_hw_version_major(void);
uint32_t get_hw_version_minor(void);
uint32_t get_hw_version_build(void);

#endif
