// SPDX-License-Identifier: GPL-2.0-only
/*
 * 项目 PianoCore
 * 文件 hwid.c
 * 作者 Codex
 * 日期 2026-12-28
 * 小米piano硬件标识兼容驱动。仅使用引导端传入的只读硬件信息。
 */
#include <linux/bitfield.h>
#include <linux/kernel.h>
#include <linux/kobject.h>
#include <linux/module.h>
#include <linux/sysfs.h>
#include <soc/qcom/socinfo.h>

#include "hwid.h"

static uint project;
static uint hwid_value;
static uint build_adc;
static uint project_adc;
module_param(project, uint, 0444);
module_param(hwid_value, uint, 0444);
module_param(build_adc, uint, 0444);
module_param(project_adc, uint, 0444);
MODULE_PARM_DESC(project, "小米硬件项目编号");
MODULE_PARM_DESC(hwid_value, "小米硬件版本编码");
MODULE_PARM_DESC(build_adc, "版本电阻采样值");
MODULE_PARM_DESC(project_adc, "项目电阻采样值");

struct mi_family {
	u32 soc;
	const char *models[14];
};

/* 保留原厂hwid.ko的项目编号映射，不把SUNP当作SUN。 */
static const struct mi_family families[] = {
	{ 457, { [1] = "zeus", "cupid", "katyusha", "ingres", "zizhan",
		 "thor", "loki", "unicorn", "ziyi", "diting", "caiwei", "mayfly" } },
	{ 519, { [1] = "nuwa", "fuxi", "wangshu", "socrates", "ishtar", "babylon" } },
	{ 557, { [1] = "shennong", "houji", "manet", "aurora", "suiren", "ruyi", "goku" } },
	{ 614, { [8] = "peridot", "chenfeng" } },
	{ 618, { [1] = "haotian", "dada", "miro", "xuanyuan", "bixi", "nirvana",
		 "onyx", "luming", [HARDWARE_PROJECT_P81] = "piano",
		 [HARDWARE_PROJECT_P82] = "yupei", [HARDWARE_PROJECT_P11] = "annibale",
		 [12] = "warsaw" } },
	{ 659, { [13] = "darwin" } },
};

const char *product_name_get(void)
{
	u32 soc = socinfo_get_id();
	size_t i;

	if (project >= ARRAY_SIZE(families[0].models))
		return "unknown";
	for (i = 0; i < ARRAY_SIZE(families); i++)
		if (soc == families[i].soc && families[i].models[project])
			return families[i].models[project];
	return "unknown";
}
EXPORT_SYMBOL(product_name_get);

uint32_t get_hw_project_adc(void)
{
	return project_adc;
}
EXPORT_SYMBOL(get_hw_project_adc);

uint32_t get_hw_build_adc(void)
{
	return build_adc;
}
EXPORT_SYMBOL(get_hw_build_adc);

uint32_t get_hw_version_platform(void)
{
	return project;
}
EXPORT_SYMBOL(get_hw_version_platform);

uint32_t get_hw_id_value(void)
{
	return hwid_value;
}
EXPORT_SYMBOL(get_hw_id_value);

uint32_t get_hw_country_version(void)
{
	return FIELD_GET(GENMASK(31, 20), hwid_value);
}
EXPORT_SYMBOL(get_hw_country_version);

uint32_t get_hw_version_major(void)
{
	return FIELD_GET(GENMASK(31, 16), hwid_value);
}
EXPORT_SYMBOL(get_hw_version_major);

uint32_t get_hw_version_minor(void)
{
	return FIELD_GET(GENMASK(15, 0), hwid_value);
}
EXPORT_SYMBOL(get_hw_version_minor);

uint32_t get_hw_version_build(void)
{
	return FIELD_GET(GENMASK(19, 16), hwid_value);
}
EXPORT_SYMBOL(get_hw_version_build);

static struct kobject *hwid_root;

static ssize_t hwid_project_show(struct kobject *k, struct kobj_attribute *a, char *buf)
{
	return sysfs_emit(buf, "0x%x\n", project);
}

static ssize_t hwid_value_show(struct kobject *k, struct kobj_attribute *a, char *buf)
{
	return sysfs_emit(buf, "0x%x\n", hwid_value);
}

static ssize_t hwid_project_adc_show(struct kobject *k, struct kobj_attribute *a, char *buf)
{
	return sysfs_emit(buf, "%u\n", project_adc);
}

static ssize_t hwid_build_adc_show(struct kobject *k, struct kobj_attribute *a, char *buf)
{
	return sysfs_emit(buf, "%u\n", build_adc);
}

static struct kobj_attribute project_attr = __ATTR_RO(hwid_project);
static struct kobj_attribute value_attr = __ATTR_RO(hwid_value);
static struct kobj_attribute project_adc_attr = __ATTR_RO(hwid_project_adc);
static struct kobj_attribute build_adc_attr = __ATTR_RO(hwid_build_adc);

static struct attribute *hwid_attrs[] = {
	&project_attr.attr, &value_attr.attr, &project_adc_attr.attr,
	&build_adc_attr.attr, NULL,
};
static const struct attribute_group hwid_group = { .attrs = hwid_attrs };

static int __init mi_hwid_init(void)
{
	int rc;

	hwid_root = kobject_create_and_add("hwid", NULL);
	if (!hwid_root)
		return -ENOMEM;
	rc = sysfs_create_group(hwid_root, &hwid_group);
	if (rc)
		kobject_put(hwid_root);
	return rc;
}

static void __exit mi_hwid_exit(void)
{
	sysfs_remove_group(hwid_root, &hwid_group);
	kobject_put(hwid_root);
}

subsys_initcall(mi_hwid_init);
module_exit(mi_hwid_exit);
MODULE_DESCRIPTION("Xiaomi piano hardware identification");
MODULE_LICENSE("GPL v2");
