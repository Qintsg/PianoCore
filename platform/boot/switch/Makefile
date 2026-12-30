# 项目 PianoSwitch
# 文件 Makefile
# 作者 Codex
# 日期 2026-12-28
# 只构建本地程序，硬件和回环卷测试须单独执行。
CFLAGS := -O2 -Wall -Wextra -Werror
BIN := private
TOOLS := resolve unlock probe-test test-fscrypt reserve-android loop-map route-check hold-share pin-query storage-report

.PHONY: native check modules report keymint-report visor cold
native: $(addprefix $(BIN)/,$(TOOLS))

$(BIN):
	mkdir -p $@

$(BIN)/resolve: src/resolve.c | $(BIN)
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LDFLAGS) -static $< -lblkid -luuid -o $@

$(BIN)/unlock: src/unlock.c | $(BIN)
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LDFLAGS) $< -lcryptsetup -luuid -o $@

$(BIN)/probe-test: tests/probe-test.cpp src/piano_probe.h | $(BIN)
	$(CXX) $(CPPFLAGS) $(CFLAGS) -std=c++17 -Isrc $< -o $@

$(BIN)/test-fscrypt: tests/test-fscrypt.c | $(BIN)
	$(CC) $(CPPFLAGS) $(CFLAGS) $< -o $@

$(BIN)/route-check: uefi/route-check.c uefi/piano_route.h | $(BIN)
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 $< -o $@

$(BIN)/reserve-android: android/native/reserve-android.c | $(BIN)
	$(CC) $(CPPFLAGS) $(CFLAGS) -static -s $< -o $@

$(BIN)/loop-map: android/native/reserve-android.c | $(BIN)
	$(CC) $(CPPFLAGS) $(CFLAGS) -DPIANO_LOOP_LAB $< -o $@

$(BIN)/hold-share: src/hold-share.c | $(BIN)
	$(CC) $(CPPFLAGS) $(CFLAGS) -static -s $< -o $@

$(BIN)/pin-query: android/native/pin-query.c | $(BIN)
	$(CC) $(CPPFLAGS) $(CFLAGS) -static -s $< -o $@

$(BIN)/storage-report: android/native/storage-report.c | $(BIN)
	$(CC) $(CPPFLAGS) $(CFLAGS) -static -s $< -o $@

check: native
	@set -e; for f in tests/*.sh scripts/*.sh tools/*.sh ubuntu/*.sh; do bash -n "$$f"; done
	@set -e; for f in runtime/*.sh android/module/*.sh android/cold/*.sh; do sh -n "$$f"; done
	@test "$$(printf 'ubuntu\n' | $(BIN)/route-check)" = ubuntu
	@test "$$(printf 'hyperos\n' | $(BIN)/route-check)" = hyperos
	@! printf 'ubuntu/..\n' | $(BIN)/route-check
	@$(BIN)/storage-report

visor:
	bash scripts/build-visor.sh "$(VISOR_SRC)"

modules:
	bash scripts/package.sh

report:
	bash scripts/package.sh --report-only

keymint-report:
	bash scripts/package-keymint.sh

cold:
	@bash scripts/package-cold.sh "$(ESP_IMAGE)" "$(ROOT_PARTUUID)"
