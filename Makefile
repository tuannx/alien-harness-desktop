ALIEN_DIR ?= /Users/tonynguyen/.gemini/antigravity/scratch/alienlang/alien
HARNESS_BIN ?= $(shell if [ -x /Users/tonynguyen/.gemini/antigravity/scratch/alienlang/alien-harness/build/alien-harness-v0.10.0 ]; then echo /Users/tonynguyen/.gemini/antigravity/scratch/alienlang/alien-harness/build/alien-harness-v0.10.0; else echo /Users/tonynguyen/.gemini/antigravity/scratch/alienlang/alien-harness/build/alien-harness; fi)
AGUL_DESKTOP_DIST ?= /Users/tonynguyen/.gemini/antigravity/scratch/Adaptive-Generative-UI-Library-AGUL/packages/desktop/dist/index.js
AGUL_DESKTOP_ALIEN_DIR ?= /Users/tonynguyen/.gemini/antigravity/scratch/Adaptive-Generative-UI-Library-AGUL/packages/desktop/alien
DSH_INVENTORY ?= /Users/tonynguyen/.gemini/antigravity/brain/1a51ee96-08db-46cb-8b26-e3f5e0eb83f7/scratch/dsh_392_inventory.json

ALIEN := $(ALIEN_DIR)/build/alien
ALIEN_RUN := $(ALIEN_DIR)/build/alien-run
ALIEN_FMT := $(ALIEN_DIR)/build/alien-fmt
ALIEN_PIT ?= $(shell command -v alien-pit 2>/dev/null || echo $(HOME)/.local/bin/alien-pit)
ALIEN_LIB := $(ALIEN_DIR)/lib
PIT_JOBS ?= 4
PIT_MIN_SCORE ?= 9000

AGUL_MODS := desktop_ir rpc_runtime protocol_router surface_planner
AGUL_SRCS := $(patsubst %,src/agul/%.aln,$(AGUL_MODS)) src/agul/agul_kernel.aln
AGUL_TESTS := $(patsubst %,tests/agul/%_test.aln,$(AGUL_MODS))
PLUGINS := desktop_ir action_cards chunked_list command_palette goal_driver plugin_registry model_registry session_sync protocol_gateway grailguard automation_scheduler trajectory_review dev_gate interrupt_guard egress_manifest vitals_advisor agentic_dx hunk_diff checkpoint_store dual_tier_decider rule_engine diag_repair ui_tokens
PLUGIN_SRCS := $(patsubst %,src/plugins/%.aln,$(PLUGINS))
TEST_SRCS := $(patsubst %,tests/pit_%_test.aln,$(PLUGINS))
HANDWRITTEN_ALN := $(PLUGIN_SRCS) $(TEST_SRCS) $(AGUL_SRCS) $(AGUL_TESTS) src/ade/ade_cli.aln src/ade/ade_touch_ui.aln

.PHONY: all sync-agul agul-emit sync-models fmt-check check test pit touch-emit swift-test swift-build macos-app e2e bench verify clean

all: agul-emit sync-models check test touch-emit e2e swift-build macos-app

sync-agul:
	mkdir -p src/agul tests/agul
	cp $(AGUL_DESKTOP_ALIEN_DIR)/desktop_ir.aln $(AGUL_DESKTOP_ALIEN_DIR)/rpc_runtime.aln $(AGUL_DESKTOP_ALIEN_DIR)/protocol_router.aln $(AGUL_DESKTOP_ALIEN_DIR)/surface_planner.aln $(AGUL_DESKTOP_ALIEN_DIR)/agul_kernel.aln src/agul/
	cp $(AGUL_DESKTOP_ALIEN_DIR)/desktop_ir.aln src/plugins/desktop_ir.aln
	cp $(AGUL_DESKTOP_ALIEN_DIR)/desktop_ir_test.aln $(AGUL_DESKTOP_ALIEN_DIR)/rpc_runtime_test.aln $(AGUL_DESKTOP_ALIEN_DIR)/protocol_router_test.aln $(AGUL_DESKTOP_ALIEN_DIR)/surface_planner_test.aln tests/agul/
	cp $(AGUL_DESKTOP_ALIEN_DIR)/desktop_ir_test.aln tests/pit_desktop_ir_test.aln

sync-models:
	node scripts/sync_models_dev.mjs

agul-emit: build/alien-harness-desktop
	mkdir -p src/ade/agul_desktop
	build/alien-harness-desktop --emit-ir src/ade/ade_surface_ir.aln
	cp src/ade/ade_surface_ir.aln src/ade/agul_desktop/alien_harness_desktop.aln

fmt-check:
	$(ALIEN_FMT) --check $(HANDWRITTEN_ALN)

check:
	@for m in $(AGUL_MODS); do \
		echo "[check agul] src/agul/$$m.aln"; \
		$(ALIEN) --check-only --strict-types --caps none --lib-dir src/agul --lib-dir $(ALIEN_LIB) --file src/agul/$$m.aln || exit 1; \
	done
	@echo "[check agul] src/agul/agul_kernel.aln"
	$(ALIEN) --check-only --strict-types --lib-dir src/agul --lib-dir src/plugins --lib-dir $(ALIEN_LIB) --file src/agul/agul_kernel.aln
	@for f in $(PLUGIN_SRCS); do \
		echo "[check] $$f"; \
		$(ALIEN) --check-only --strict-types --caps none --lib-dir src/plugins --lib-dir src/agul --lib-dir $(ALIEN_LIB) --file $$f || exit 1; \
	done
	@echo "[check] src/ade/ade_surface_ir.aln"
	$(ALIEN) --check-only --strict-types --caps none --lib-dir $(ALIEN_LIB) --file src/ade/ade_surface_ir.aln

test:
	@mkdir -p build/tests
	@for m in $(AGUL_MODS); do \
		echo "[test agul -O2] $$m"; \
		$(ALIEN) --acr --strict-types --lib-dir src/agul --lib-dir $(ALIEN_LIB) -O2 --file tests/agul/$${m}_test.aln --bin build/tests/agul_$${m}_o2 || exit 1; \
		build/tests/agul_$${m}_o2 || exit 1; \
		echo "[test agul gc64k] $$m"; \
		$(ALIEN_RUN) --no-cache --strict-types --lib-dir src/agul --lib-dir $(ALIEN_LIB) --gc-size 65536 tests/agul/$${m}_test.aln || exit 1; \
	done
	@for p in $(PLUGINS); do \
		echo "[test -O2] $$p"; \
		$(ALIEN) --acr --strict-types --lib-dir src/plugins --lib-dir src/agul --lib-dir $(ALIEN_LIB) -O2 --file tests/pit_$${p}_test.aln --bin build/tests/$${p}_o2 || exit 1; \
		build/tests/$${p}_o2 || exit 1; \
		echo "[test gc64k] $$p"; \
		$(ALIEN_RUN) --no-cache --strict-types --lib-dir src/plugins --lib-dir src/agul --lib-dir $(ALIEN_LIB) --gc-size 65536 tests/pit_$${p}_test.aln || exit 1; \
	done

pit:
	@set -eu; \
	if [ ! -x "$(ALIEN_PIT)" ]; then \
		echo "pit: missing alien-pit at $(ALIEN_PIT)" >&2; exit 1; \
	fi; \
	mkdir -p build/pit; \
	for m in $(AGUL_MODS); do \
		echo "[pit agul] $$m"; \
		"$(ALIEN_PIT)" run --target "src/agul/$${m}.aln" --jobs "$(PIT_JOBS)" --stage-dir . \
			--min-score "$(PIT_MIN_SCORE)" \
			--build-cmd "mkdir -p build/pit && $(ALIEN) --no-cache --strict-types --lib-dir src/agul --lib-dir $(ALIEN_LIB) --file tests/agul/$${m}_test.aln --link-exe build/pit/agul-$${m}-test" \
			--test-cmd "./build/pit/agul-$${m}-test" || exit 1; \
	done; \
	for p in $(PLUGINS); do \
		echo "[pit] $$p"; \
		rm -f "build/pit/$${p}.status" "build/pit/$${p}.json"; \
		if "$(ALIEN_PIT)" run --target "src/plugins/$${p}.aln" --jobs "$(PIT_JOBS)" --stage-dir . \
			--stage-exclude ".git,.build,build,macos/AlienHarnessADE/.build" \
			--min-score "$(PIT_MIN_SCORE)" \
			--build-cmd "mkdir -p build/pit && $(ALIEN) --no-cache --strict-types --lib-dir src/plugins --lib-dir src/agul --lib-dir $(ALIEN_LIB) --file tests/pit_$${p}_test.aln --link-exe build/pit/$${p}-test" \
			--test-cmd "./build/pit/$${p}-test" \
			--json "build/pit/$${p}.json"; then \
			printf 'PASS\n' > "build/pit/$${p}.status"; \
		else \
			rm -f "build/pit/$${p}.status"; \
			exit 1; \
		fi; \
	done

touch-emit:
	@mkdir -p build/touch-swift-headless macos/AlienHarnessADE/Sources/AlienHarnessADECore
	$(ALIEN_RUN) --no-cache $(ALIEN_DIR)/examples/touch/emit_bytecode.aln src/ade/ade_touch_ui.aln build/ade_touch_ui.ambc
	$(ALIEN_RUN) --lib-dir $(ALIEN_LIB) $(ALIEN_DIR)/examples/touch/emit_swift.aln src/ade/ade_touch_ui.aln --out build/touch-swift-headless --app-name AlienHarnessADETouch --mode eject --headless --release --force
	cd build/touch-swift-headless && swift build
	$(ALIEN_RUN) --lib-dir $(ALIEN_LIB) $(ALIEN_DIR)/examples/touch/emit_swift.aln src/ade/ade_touch_ui.aln --out macos/AlienHarnessADE/Sources/AlienHarnessADECore/AlienHarnessADETouchGenerated.swift --app-name AlienHarnessADETouch --mode codegen --release --force

swift-test:
	cd macos/AlienHarnessADE && swift test -j 4

swift-build:
	cd macos/AlienHarnessADE && swift build -c release
	macos/AlienHarnessADE/.build/release/AlienHarnessADE --smoke-rpc --harness "$(HARNESS_BIN)" --workspace "$(CURDIR)"
	macos/AlienHarnessADE/.build/release/AlienHarnessADE --smoke-import
	macos/AlienHarnessADE/.build/release/AlienHarnessADE --smoke-memory
	macos/AlienHarnessADE/.build/release/AlienHarnessADE --smoke-vitals --harness "$(HARNESS_BIN)" --workspace "$(CURDIR)"
	macos/AlienHarnessADE/.build/release/AlienHarnessADE --smoke-dev-tools --workspace "$(CURDIR)"
	macos/AlienHarnessADE/.build/release/AlienHarnessADE --smoke-protocols --harness "$(HARNESS_BIN)" --workspace "$(CURDIR)"
	macos/AlienHarnessADE/.build/release/AlienHarnessADE --smoke-dx --harness "$(HARNESS_BIN)" --workspace "$(CURDIR)"
	macos/AlienHarnessADE/.build/release/AlienHarnessADE --smoke-hunk-checkpoint --harness "$(HARNESS_BIN)" --workspace "$(CURDIR)"
	macos/AlienHarnessADE/.build/release/AlienHarnessADE --smoke-rules-diag --harness "$(HARNESS_BIN)" --workspace "$(CURDIR)"
	macos/AlienHarnessADE/.build/release/AlienHarnessADE --verify-window --workspace "$(CURDIR)"

macos-app: build/alien-harness-desktop swift-build
	@rm -rf build/AlienHarnessADE.app
	@mkdir -p build/AlienHarnessADE.app/Contents/MacOS build/AlienHarnessADE.app/Contents/Resources
	@cp macos/AlienHarnessADE/.build/release/AlienHarnessADE build/AlienHarnessADE.app/Contents/MacOS/AlienHarnessADE
	@strip -x build/AlienHarnessADE.app/Contents/MacOS/AlienHarnessADE
	@cp build/alien-harness-desktop build/AlienHarnessADE.app/Contents/Resources/alien-harness-desktop
	@chmod +x build/AlienHarnessADE.app/Contents/Resources/alien-harness-desktop
	@rm -rf build/AlienHarnessADE.app/Contents/Resources/skills
	@cp -R skills build/AlienHarnessADE.app/Contents/Resources/skills
	@printf '%s\n' \
		'<?xml version="1.0" encoding="UTF-8"?>' \
		'<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
		'<plist version="1.0"><dict>' \
		'  <key>CFBundleName</key><string>Alien Harness ADE</string>' \
		'  <key>CFBundleDisplayName</key><string>Alien Harness ADE</string>' \
		'  <key>CFBundleExecutable</key><string>AlienHarnessADE</string>' \
		'  <key>CFBundleIdentifier</key><string>io.tuannx.alien-harness-desktop</string>' \
		'  <key>CFBundlePackageType</key><string>APPL</string>' \
		'  <key>CFBundleShortVersionString</key><string>0.3.0</string>' \
		'  <key>CFBundleVersion</key><string>2</string>' \
		'  <key>LSMinimumSystemVersion</key><string>14.0</string>' \
		'  <key>NSHighResolutionCapable</key><true/>' \
		'</dict></plist>' > build/AlienHarnessADE.app/Contents/Info.plist
	@codesign --force --sign - build/AlienHarnessADE.app
	@echo "[PASS] macos-app: build/AlienHarnessADE.app (bundled Pure-Alien AGUL Desktop kernel)"

build/alien-harness-desktop: src/ade/ade_cli.aln src/ade/ade_surface_ir.aln $(AGUL_SRCS) $(PLUGIN_SRCS)
	@mkdir -p build
	$(ALIEN) --acr --strict-types --lib-dir src/agul --lib-dir src/plugins --lib-dir src/ade --lib-dir $(ALIEN_LIB) -O2 --file src/ade/ade_cli.aln --bin build/alien-harness-desktop

e2e: build/alien-harness-desktop
	build/alien-harness-desktop --check-spec
	build/alien-harness-desktop --kernel-smoke
	build/alien-harness-desktop --rpc-smoke --harness "$(HARNESS_BIN)" --workspace "$(CURDIR)"
	build/alien-harness-desktop --acp-smoke --harness "$(HARNESS_BIN)" --workspace "$(CURDIR)"

bench: build/alien-harness-desktop
	build/alien-harness-desktop --bench

verify:
	ALIEN_DIR="$(ALIEN_DIR)" HARNESS_BIN="$(HARNESS_BIN)" AGUL_DESKTOP_DIST="$(AGUL_DESKTOP_DIST)" python3 scripts/verify_parity.py

clean:
	rm -rf build macos/AlienHarnessADE/.build
