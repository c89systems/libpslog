SHELL := bash
.DEFAULT_GOAL := help
MAKEFLAGS += --no-builtin-rules
.NOTPARALLEL:
export CMAKE_BUILD_PARALLEL_LEVEL ?= 2
# An empty Make selection resolves from the checkout instead of a CMake cache.
export PSLOG_VERSION_OVERRIDE ?=

DEBUG_PRESET := debug
HOST_PRESET := host
FUZZ_PRESET := fuzz
COVERAGE_PRESET := coverage

CROSS_RELEASE_PRESETS := \
	aarch64-linux-gnu-release \
	aarch64-linux-musl-release \
	armhf-linux-gnu-release \
	armhf-linux-musl-release
LUA_RELEASE_VERSION := $(shell ./lua/scripts/release_version.sh . '$(subst ','"'"',$(PSLOG_VERSION_OVERRIDE))' || printf 'INVALID')
LUA_DIST_DIR := dist
LUA_RELEASE_ROCKSPEC := $(LUA_DIST_DIR)/lua-pslog-$(LUA_RELEASE_VERSION)-1.rockspec
LUA_RELEASE_PACK_DIR := build/lua-release-pack
LUA_RELEASE_STAGE_NAME := lua-pslog-$(LUA_RELEASE_VERSION)
LUA_RELEASE_STAGE_DIR := $(LUA_RELEASE_PACK_DIR)/$(LUA_RELEASE_STAGE_NAME)
LUA_RELEASE_STAGE_SCRIPT := lua/scripts/stage_release_sources.sh
LUA_RELEASE_SOURCE_TARBALL := $(LUA_DIST_DIR)/$(LUA_RELEASE_STAGE_NAME).tar.gz
LUA_RELEASE_PACK_ROCKSPEC := $(LUA_RELEASE_PACK_DIR)/lua-pslog-$(LUA_RELEASE_VERSION)-1.rockspec
LUA_RELEASE_ROCK := $(LUA_DIST_DIR)/lua-pslog-$(LUA_RELEASE_VERSION)-1.src.rock
LUA_ROCK_TREE := build/luarocks
LUA_ROCKSPEC := $(LUA_ROCK_TREE)/lua-pslog-$(LUA_RELEASE_VERSION)-1.rockspec
LUA_ROCK_STAMP := $(LUA_ROCK_TREE)/.installed.stamp
LUA_ROCKS ?= luarocks
# Resolve optional LuaRocks state only for Lua targets.  Immediate $(shell ...)
# expansion would make every C-only Make command depend on LuaRocks.
LUA_STAGED_ROOT := build/lua-host
LUA_STAGED_INCLUDE_DIR := $(LUA_STAGED_ROOT)/include
LUA_STAGED_LIB_DIR := $(LUA_STAGED_ROOT)/lib
LUA_STAGED_LUA_DEPS := $(LUA_STAGED_ROOT)/.staged.stamp
LUA_SDK_PREFIX := build/lua-sdk
LUA_SDK_INCLUDE_DIR := $(LUA_SDK_PREFIX)/include
LUA_SDK_LIB_DIR := $(LUA_SDK_PREFIX)/lib
LUA_SDK_STAMP := $(LUA_SDK_PREFIX)/.installed.stamp
LUA_LOCAL_LIBDIR := $(LUA_SDK_LIB_DIR)
LUA_ROCK_SOURCES := \
	lua/scripts/build_local_rock.sh \
	lua/lua-pslog.rockspec.in \
	lua/scripts/check_binding_boundary.sh \
	lua/scripts/render_release_rockspec.sh \
	lua/scripts/release_version.sh \
	lua/pslog/init.lua \
	lua/src/pslog_lua.c \
	include/pslog_lua.h \
	include/pslog.h
GO_PRODUCTION_DATASET := gobencher/benchmark/production_data_generated.go
GO_PRODUCTION_DATASET_SOURCE := bench/bench_production_dataset.c
GO_PRODUCTION_DATASET_TOOL := bench/gen_go_production_dataset.c
GO_CKVFMT_WRAPPERS := gobencher/benchmark/cpslog_kvfmt_generated.go
HOST_GENERATED_VERSION_HEADER := build/host/generated/include/pslog_version.h
HOST_C_COMPILER = $(shell sed -n 's/^CMAKE_C_COMPILER:[^=]*=//p' build/host/CMakeCache.txt | head -n 1)
HOST_CXX_COMPILER = $(shell cxx=$$(sed -n 's/^CMAKE_CXX_COMPILER:[^=]*=//p' build/host/CMakeCache.txt | head -n 1); override=$$(sed -n 's/^PSLOG_ALLOW_HOST_COMPILER:[^=]*=//p' build/host/CMakeCache.txt | tail -n 1); if [ -n "$$cxx" ]; then printf '%s\n' "$$cxx"; elif [ "$$(uname -s)" = Darwin ] || [ "$$override" = 1 ] || [ "$$override" = ON ] || [ "$$override" = TRUE ] || [ "$$override" = YES ]; then command -v c++ 2>/dev/null || true; fi)

BENCH_ITERS ?= 200000
FUZZ_TIME ?= 30
FUZZ_LONG_TIME ?= 300
GO_BENCH_COUNT ?= 1
ELEVATORPITCH_ARGS ?=
TIMED := ./scripts/run_timed.sh
RELEASE_TIMING_FILE := $(CURDIR)/build/release-timings.tsv

.PHONY: \
	help \
	build \
	configure-debug \
	build-debug \
	build-host \
	build-release \
	format \
	format-check \
	test \
	test-debug \
	test-host \
	test-all \
	deps-debug \
	deps-release \
	deps-cross \
	clangd \
	valgrind \
	coverage \
	fuzz \
	fuzz-smoke \
	fuzz-long \
	bench \
	bench-gate \
	benchmarks-c \
	benchmarks-gobencher \
	benchmarks-go \
	benchmarks-all \
	benchmarks \
	elevatorpitch \
	gobencher-tests \
	prepare-gobencher-data \
	perf-gate \
	bench-freeze-baseline \
	cross-build \
	cross-test \
	test-cross \
	package \
	package-source \
	package-source-smoke \
	package-single-header \
	package-checksums \
	package-verify \
	verify-release-privacy \
	lifecycle-version-contract \
	release-matrix \
	require-release-compiler \
	finalize-slice \
	release-pipeline \
	prerelease \
	prerelease-hardening \
	print-release-version \
	release-lua-artifacts \
	lua-release-dist \
	lua-env \
	lua-rock \
	lua-test \
	verify-lua-artifacts \
	release \
	clean \
	clean-dist \
	FORCE

help:
	@printf '%s\n' \
		'make build           Configure and build the debug preset.' \
		'make deps-debug      Provision the pinned native Bootlin collection (normally automatic).' \
		'make deps-release    Provision all pinned Linux release collections (normally automatic).' \
		'make deps-cross      Provision the pinned non-host Linux collections (normally automatic).' \
		'make build-debug     Alias for make build.' \
		'make build-host      Configure and build the local development build.' \
		'make build-release   Configure and build the full shipped release build matrix.' \
		'make format          Run clang-format on repo C/C header sources.' \
		'make format-check    Check formatting without modifying source.' \
		'make clangd          Check native debug sources with host clangd.' \
		'make test            Run the debug C test suite.' \
		'make test-debug      Alias for make test.' \
		'make test-host       Build and run the local CTest suite.' \
		'make test-all        Run C tests, native hardening, Go gobencher tests, and the Go-vs-C perf gate.' \
		'make valgrind        Run the native Valgrind memory-check gate.' \
		'make coverage        Run the coverage preset and generate coverage-report.' \
		'make fuzz            Run a bounded native AFL++ fuzz job.' \
		'make fuzz-smoke      Run a short fuzz smoke pass.' \
		'make fuzz-long       Run a longer native AFL++ fuzz job (FUZZ_LONG_TIME=$(FUZZ_LONG_TIME)).' \
		'make bench           Alias for make benchmarks.' \
		'make bench-gate      Alias for make perf-gate.' \
		'make benchmarks-c    Run the pure C benchmark matrix (BENCH_ITERS=$(BENCH_ITERS)).' \
		'make benchmarks-gobencher Run the full gobencher benchmark suite.' \
		'make benchmarks-all  Run both C and gobencher benchmark suites.' \
		'make benchmarks      Alias for make benchmarks-all.' \
		'make elevatorpitch   Run the live Go/C/Lua comparison chart.' \
		'make gobencher-tests Run all Go gobencher tests.' \
		'make perf-gate       Compare performance against this host’s baseline.' \
		'make bench-freeze-baseline  Intentionally capture this host’s C/Lua baseline.' \
		'make cross-build     Build all non-host cross release presets.' \
		'make cross-test      Test all non-host cross release presets.' \
		'make test-cross      Alias for make cross-test.' \
		'make package         Build host C package artifacts and Lua artifacts.' \
		'make package-source  Build the source release archive.' \
		'make package-source-smoke Verify the source archive builds outside git.' \
		'make package-single-header Build the single-header release artifact.' \
		'make package-checksums Generate the release checksum manifest.' \
		'make package-verify  Verify the host SDK and source archives.' \
		'make verify-release-privacy Run checksum-manifest privacy/relocatability gate.' \
		'make lifecycle-version-contract Verify exact lightweight Git-tag version resolution.' \
		'make release-matrix  Build/test/package the release target matrix.' \
		'make finalize-slice  Run formatting and focused local verification.' \
		'make prerelease      Run deterministic local pre-release checks.' \
		'make release         Clean, run prerelease proof, and write build/release-timings.tsv.' \
		'make prerelease-hardening Run prerelease plus the long AFL++ fuzz pass.' \
		'make print-release-version Print the version used by release artifacts.' \
		'make release-lua-artifacts Build the standalone Lua release artifacts.' \
		'make lua-rock        Install a local C SDK and build the Lua module into build/luarocks.' \
		'make lua-env         Print shell exports for the repo-local Lua rock.' \
		'make lua-test        Run the Lua binding smoke tests.' \
		'make prepare-gobencher-data Regenerate deterministic Go benchmark inputs.' \
		'make clean           Remove build/, dist/, and local .cache/ generated state.' \
		'make clean-dist      Remove dist/ release artifacts.'

configure-debug:
	./scripts/configure_cmake.sh --preset $(DEBUG_PRESET)

build: configure-debug
	cmake --build --preset $(DEBUG_PRESET)

deps-debug:
	./scripts/cpkt-toolchains.sh ensure x86_64-linux-gnu

deps-release:
	./scripts/cpkt-toolchains.sh ensure all

deps-cross:
	@set -e; for target in aarch64-linux-gnu aarch64-linux-musl armhf-linux-gnu armhf-linux-musl; do \
		./scripts/cpkt-toolchains.sh ensure "$$target"; \
	done

build-debug: build

build-host:
	./scripts/configure_cmake.sh --preset $(HOST_PRESET)
	cmake --build --preset $(HOST_PRESET)

build-release:
	@set -e; mapfile -t targets < cmake/release-targets.txt; \
	(($${#targets[@]})) || { printf '%s\n' 'No release targets listed in cmake/release-targets.txt' >&2; exit 1; }; \
	for target in "$${targets[@]}"; do \
		preset="$$target-release"; \
		./scripts/configure_cmake.sh --preset "$$preset"; \
		cmake --build --preset "$$preset"; \
	done

format: configure-debug
	cmake --build --preset format

format-check: configure-debug
	cmake --build --preset format-check

clangd: build
	./scripts/clangd_check.sh

test: build
	$(TIMED) test ctest --preset $(DEBUG_PRESET) --output-on-failure

test-debug: test

test-host: build-host
	ctest --preset $(HOST_PRESET) --output-on-failure

gobencher-tests: build-host lua-rock $(GO_PRODUCTION_DATASET) $(GO_CKVFMT_WRAPPERS)
	cd gobencher && "$(CURDIR)/scripts/local-go.sh" test -count=1 ./...

bench-freeze-baseline: gobencher-tests
	CC="$(HOST_C_COMPILER)" CXX="$(HOST_CXX_COMPILER)" ./bench/run_rebaseline.sh

perf-gate: gobencher-tests
	CC="$(HOST_C_COMPILER)" CXX="$(HOST_CXX_COMPILER)" ./bench/run_perf_gate.sh

test-all: test valgrind fuzz-smoke cross-test perf-gate

valgrind: configure-debug
	@grep -Fxq 'PSLOG_BOOTLIN_TOOLCHAIN:BOOL=TRUE' build/$(DEBUG_PRESET)/CMakeCache.txt || { printf '%s\n' 'Valgrind requires the native x86-64 Bootlin Debug build.' >&2; exit 1; }
	cmake --build --preset valgrind
	$(TIMED) valgrind env GLIBC_TUNABLES=glibc.pthread.stack_cache_size=0 \
		valgrind --leak-check=full --track-origins=yes --error-exitcode=1 \
		./build/$(DEBUG_PRESET)/pslog_valgrind_facade_tests

coverage:
	./scripts/configure_cmake.sh --preset $(COVERAGE_PRESET)
	cmake --build --preset coverage-report

fuzz:
	./scripts/fuzz.sh run $(FUZZ_TIME)

fuzz-smoke:
	./scripts/fuzz.sh smoke 5

fuzz-long:
	./scripts/fuzz.sh long $(FUZZ_LONG_TIME)

benchmarks-c: build-host
	./build/host/pslog_bench $(BENCH_ITERS) all

benchmarks-gobencher: build-host lua-rock $(GO_PRODUCTION_DATASET) $(GO_CKVFMT_WRAPPERS)
	cd gobencher && CC="$(HOST_C_COMPILER)" CXX="$(HOST_CXX_COMPILER)" "$(CURDIR)/scripts/local-go.sh" test ./benchmark -run '^$$' -bench . -benchmem -count=$(GO_BENCH_COUNT)

benchmarks-go: benchmarks-gobencher

benchmarks-all: benchmarks-c benchmarks-gobencher

benchmarks: benchmarks-all

bench: benchmarks

bench-gate: perf-gate

elevatorpitch: build-host lua-rock $(GO_PRODUCTION_DATASET) $(GO_CKVFMT_WRAPPERS)
	eval "$$($(LUA_ROCKS) path --tree $(LUA_ROCK_TREE))" && cd gobencher && CC="$(HOST_C_COMPILER)" CXX="$(HOST_CXX_COMPILER)" "$(CURDIR)/scripts/local-go.sh" run ./cmd/elevatorpitch $(ELEVATORPITCH_ARGS)

cross-build:
	@set -e; for preset in $(CROSS_RELEASE_PRESETS); do \
		./scripts/configure_cmake.sh --preset "$$preset"; \
		cmake --build --preset "$$preset"; \
	done

cross-test: cross-build
	@set -e; for preset in $(CROSS_RELEASE_PRESETS); do \
		ctest --preset "$$preset" --output-on-failure; \
	done

test-cross: cross-test

package:
	./scripts/configure_cmake.sh --preset $(HOST_PRESET)
	cmake --build build/$(HOST_PRESET) --target package-archive package-single-header package-source
	$(MAKE) release-lua-artifacts

package-source:
	./scripts/configure_cmake.sh --preset $(HOST_PRESET)
	cmake --build build/$(HOST_PRESET) --target package-source

package-source-smoke:
	./scripts/configure_cmake.sh --preset $(HOST_PRESET)
	cmake "-DPSLOG_ROOT=$(CURDIR)" "-DPSLOG_BINARY_DIR=$(CURDIR)/build/$(HOST_PRESET)" "-DPSLOG_VERSION=$(LUA_RELEASE_VERSION)" -DPSLOG_TOOLCHAIN_RELATIVE=cmake/toolchains/host.cmake -P tests/source_archive_smoke_test.cmake

package-single-header:
	./scripts/configure_cmake.sh --preset $(HOST_PRESET)
	cmake --build build/$(HOST_PRESET) --target package-single-header

package-checksums:
	./scripts/configure_cmake.sh --preset $(HOST_PRESET)
	cmake --build build/$(HOST_PRESET) --target package-checksums

package-verify: build-host
	ctest --test-dir build/$(HOST_PRESET) -R '^package_archives_test$$' --output-on-failure --stop-on-failure --no-tests=error
	$(MAKE) package-source-smoke

verify-release-privacy:
	./scripts/verify_release_privacy.sh --build-dir build/x86_64-linux-gnu-release --target-id x86_64-linux-gnu --darwin-build-dir build/arm64-apple-darwin-release

release-matrix:
	LUA_ROCKS="$(LUA_ROCKS)" ./scripts/run_linux_release_matrix.sh

lifecycle-version-contract:
	./scripts/lifecycle_version_contract.sh

finalize-slice: format clangd build-host
	./scripts/configure_cmake.sh --preset $(HOST_PRESET)
	ctest --test-dir build/$(HOST_PRESET) -R '^(pslog_tests|pslog_single_header_tests|example_integration_test|public_symbol_visibility_test)$$' --output-on-failure --stop-on-failure --no-tests=error

require-release-compiler:
	bash scripts/require-release-compiler.sh

release-pipeline: require-release-compiler format-check test valgrind fuzz-smoke lua-test perf-gate release-matrix

prerelease: release-pipeline

prerelease-hardening: prerelease fuzz-long

print-release-version:
	@./lua/scripts/release_version.sh

release-lua-artifacts: $(LUA_RELEASE_ROCKSPEC) $(LUA_RELEASE_SOURCE_TARBALL) $(LUA_RELEASE_ROCK)

lua-release-dist:
	@test ! -L "$(LUA_DIST_DIR)" || { printf '%s\n' 'Refusing redirected Lua release output directory.' >&2; exit 1; }
	cmake "-DPSLOG_ROOT=$(CURDIR)" "-DPSLOG_VERSION=$(LUA_RELEASE_VERSION)" \
		-DPSLOG_INVALIDATE_CHECKSUMS=ON -P cmake/package_checksums.cmake

$(LUA_RELEASE_PACK_DIR):
	mkdir -p "$(LUA_RELEASE_PACK_DIR)"

$(LUA_DIST_DIR):
	mkdir -p "$(LUA_DIST_DIR)"

# Staging reads committed inputs, whose changes can leave working-tree mtimes untouched.
$(LUA_RELEASE_STAGE_DIR): FORCE $(LUA_SDK_STAMP) | $(LUA_RELEASE_PACK_DIR)
	rm -rf "$(LUA_RELEASE_STAGE_DIR)"
	bash "$(LUA_RELEASE_STAGE_SCRIPT)" "$(CURDIR)" "$(LUA_RELEASE_STAGE_DIR)" "$(LUA_RELEASE_VERSION)" "$(LUA_SDK_INCLUDE_DIR)/pslog_version.h"

$(LUA_RELEASE_ROCKSPEC): $(LUA_RELEASE_STAGE_DIR) Makefile | lua-release-dist $(LUA_DIST_DIR)
	cd "$(LUA_RELEASE_STAGE_DIR)" && ./lua/scripts/render_release_rockspec.sh "$(LUA_RELEASE_VERSION)" "$(CURDIR)/$@"

$(LUA_RELEASE_PACK_ROCKSPEC): Makefile $(LUA_RELEASE_STAGE_DIR)
	cd "$(LUA_RELEASE_STAGE_DIR)" && ./lua/scripts/render_release_rockspec.sh "$(LUA_RELEASE_VERSION)" "../$(notdir $(LUA_RELEASE_PACK_ROCKSPEC))" "file://$(notdir $(LUA_RELEASE_SOURCE_TARBALL))" ""

$(LUA_RELEASE_SOURCE_TARBALL): $(LUA_RELEASE_STAGE_DIR) cmake/pslog_archive.cmake | lua-release-dist $(LUA_DIST_DIR)
	cmake "-DPSLOG_ROOT=$(CURDIR)" "-DPSLOG_ARCHIVE=$(CURDIR)/$@" \
		"-DPSLOG_ARCHIVE_PARENT=$(CURDIR)/$(LUA_RELEASE_PACK_DIR)" \
		"-DPSLOG_ARCHIVE_ENTRY=$(LUA_RELEASE_STAGE_NAME)" -P cmake/pslog_archive.cmake

$(LUA_RELEASE_ROCK): $(LUA_RELEASE_PACK_ROCKSPEC) $(LUA_RELEASE_ROCKSPEC) $(LUA_RELEASE_SOURCE_TARBALL) lua/scripts/pack_source_rock.sh
	./lua/scripts/pack_source_rock.sh "$(LUA_ROCKS)" "$(CURDIR)/$(LUA_RELEASE_PACK_ROCKSPEC)" "$(CURDIR)/$(LUA_RELEASE_SOURCE_TARBALL)" "$(CURDIR)/$@"

lua-rock: $(LUA_ROCK_STAMP)

lua-env:
	@printf '%s\n' 'eval "$$($(LUA_ROCKS) path --tree $(LUA_ROCK_TREE))"'

prepare-gobencher-data: lua-rock $(GO_PRODUCTION_DATASET) $(GO_CKVFMT_WRAPPERS)

$(LUA_ROCKSPEC): $(LUA_ROCK_SOURCES)
	mkdir -p "$(LUA_ROCK_TREE)"
	./lua/scripts/render_release_rockspec.sh "$(LUA_RELEASE_VERSION)" "$(LUA_ROCKSPEC)" "git+file://$(CURDIR)"

$(LUA_STAGED_LUA_DEPS): FORCE
	./scripts/configure_cmake.sh --source cmake/lua --build build/lua-runtime --target host -- -DCMAKE_BUILD_TYPE=Release
	cmake --build build/lua-runtime --target stage-lua

$(LUA_SDK_STAMP): build-host
	cmake --build --preset $(HOST_PRESET) --target stage-lua-sdk

# The stamp records the resolved tool used by the last successful install.
$(LUA_ROCK_STAMP): $(LUA_ROCKSPEC) $(LUA_ROCK_SOURCES) $(LUA_STAGED_LUA_DEPS) $(LUA_SDK_STAMP) FORCE
	@set -eu; rocks=$$(type -P -- "$(LUA_ROCKS)") || { printf 'LuaRocks executable unavailable: %s\n' "$(LUA_ROCKS)" >&2; exit 1; }; \
	rock_installed() { \
		[[ -f "$(LUA_ROCK_TREE)/lib/lua/5.5/pslog/core.so" && \
		   -f "$(LUA_ROCK_TREE)/share/lua/5.5/pslog/init.lua" && \
		   -f "$(LUA_ROCK_TREE)/share/lua/5.5/pslog_lua.h" ]]; \
	}; \
	if [[ -z "$(filter-out FORCE,$?)" && -f "$@" && ! "$$rocks" -nt "$@" && "$$(cat "$@")" == "$$rocks" ]] && rock_installed; then exit 0; fi; \
	rm -f "$@"; \
	bash lua/scripts/build_local_rock.sh "$$rocks" "$(CURDIR)/$(LUA_ROCKSPEC)" "$(CURDIR)/$(LUA_ROCK_TREE)" "$(HOST_C_COMPILER)"; \
	rock_installed || { printf 'LuaRocks did not install the libpslog module, facade, and interop header under %s\n' "$(LUA_ROCK_TREE)" >&2; exit 1; }; \
	printf '%s\n' "$$rocks" > "$@"

lua-test: lua-rock
	./scripts/configure_cmake.sh --preset debug-lua
	cmake --build --preset debug-lua --target pslog_lua_interop_tests
	LUA_ROCKS="$(LUA_ROCKS)" ctest --preset debug-lua -R '^(pslog_lua_interop_tests|lua_installed_facade_test)$$'

verify-lua-artifacts: $(LUA_STAGED_LUA_DEPS)
	LUA_ROCKS="$(LUA_ROCKS)" ctest --test-dir build/lua-runtime -R '^lua_release_artifacts_test$$' --output-on-failure --stop-on-failure --no-tests=error

$(GO_PRODUCTION_DATASET): $(HOST_GENERATED_VERSION_HEADER) $(GO_PRODUCTION_DATASET_TOOL) $(GO_PRODUCTION_DATASET_SOURCE)
	@set -eu; tmp_bin="$$(mktemp "$(CURDIR)/build/.gen_go_production_dataset.XXXXXX")"; tmp_output="$$(mktemp "$(CURDIR)/build/.gen_go_production_dataset_output.XXXXXX")"; \
	trap 'rm -f "$$tmp_bin" "$$tmp_output"' EXIT; \
	rm -f "$$tmp_bin"; \
	mapfile -t link_options < "build/$(HOST_PRESET)/pslog-local-link-options"; \
		"$(HOST_C_COMPILER)" -std=c99 -O2 -I"$(CURDIR)" -I"$(CURDIR)/include" -I"$(CURDIR)/build/host/generated/include" "$(GO_PRODUCTION_DATASET_TOOL)" "$(GO_PRODUCTION_DATASET_SOURCE)" "$${link_options[@]}" -o "$$tmp_bin"; \
		"$$tmp_bin" >"$$tmp_output"; \
	mv "$$tmp_output" "$(GO_PRODUCTION_DATASET)"

$(GO_CKVFMT_WRAPPERS): $(GO_PRODUCTION_DATASET) $(LUA_SDK_STAMP) gobencher/cmd/gen_ckvfmt_wrappers/main.go gobencher/benchmark/cpslog_kvfmt.go
	cd gobencher/benchmark && CC="$(HOST_C_COMPILER)" CXX="$(HOST_CXX_COMPILER)" "$(CURDIR)/scripts/local-go.sh" run ../cmd/gen_ckvfmt_wrappers

release:
	$(MAKE) lifecycle-version-contract
	PKT_TIMING_FILE="$(RELEASE_TIMING_FILE)" $(TIMED) release-clean $(MAKE) clean
	PKT_TIMING_FILE="$(RELEASE_TIMING_FILE)" $(TIMED) release-pipeline $(MAKE) release-pipeline
	@printf 'Release timings: %s\n' "$(RELEASE_TIMING_FILE)"

clean:
	./scripts/clean.sh

clean-dist:
	./scripts/clean.sh --dist-only
