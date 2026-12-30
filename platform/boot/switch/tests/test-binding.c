// SPDX-License-Identifier: GPL-2.0-only
/*
 * 项目 PianoCore
 * 文件 test-binding.c
 * 作者 Codex
 * 日期 2026-12-30
 * 在ARM64用户进程中运行内核的关联条件。只比较公开编号，不调用授权接口。
 */
#include <linux/piano_sleep.h>

int main(void)
{
	struct piano_boot_binding record = {};
	const uuid_t first = UUID_INIT(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11);
	const uuid_t second = UUID_INIT(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12);

	if (!piano_empty_binding(&record) || piano_cross_boot(&record) ||
	    piano_snapshot_matches(&uuid_null, &uuid_null))
		return 1;
	record.snapshot = first;
	if (piano_empty_binding(&record) || piano_cross_boot(&record))
		return 2;
	record.source = 1;
	if (piano_cross_boot(&record))
		return 3;
	record.current_boot = 1;
	if (piano_cross_boot(&record))
		return 4;
	record.current_boot = 2;
	if (!piano_cross_boot(&record) || !piano_snapshot_matches(&first, &record.snapshot) ||
	    !piano_resume_matches(&record, 1, &first))
		return 5;
	if (piano_resume_matches(&record, 3, &first) ||
	    piano_resume_matches(&record, 1, &second) || piano_snapshot_matches(&first, &second))
		return 6;
	record.snapshot = uuid_null;
	if (piano_cross_boot(&record) || piano_empty_binding(&record) ||
	    piano_resume_matches(&record, 1, &uuid_null))
		return 7;
	record.snapshot = first;
	record.source = 0;
	if (piano_cross_boot(&record) || piano_resume_matches(&record, 0, &first))
		return 8;
	return 0;
}
