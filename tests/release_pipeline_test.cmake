if(NOT DEFINED PSLOG_ROOT)
    message(FATAL_ERROR "PSLOG_ROOT is required")
endif()

# This is deliberately structural: make -n still executes recursive $(MAKE)
# recipes, which makes a clean-tree release-contract test materialize outputs.
file(READ "${PSLOG_ROOT}/Makefile" makefile)

if(NOT makefile MATCHES "prerelease: release-pipeline")
    message(FATAL_ERROR "prerelease does not invoke the shared release-pipeline")
endif()
if(NOT makefile MATCHES "release:\n[ \t]*\\$\\(MAKE\\) lifecycle-version-contract\n[ \t]*PKT_TIMING_FILE=.*release-clean \\$\\(MAKE\\) clean\n[ \t]*PKT_TIMING_FILE=.*release-pipeline \\$\\(MAKE\\) release-pipeline")
    message(FATAL_ERROR "release must verify the version contract before cleaning and invoking the shared release-pipeline")
endif()

if(NOT makefile MATCHES "release-pipeline: require-release-compiler format-check test valgrind fuzz-smoke gobencher-tests lua-test perf-gate release-matrix")
    message(FATAL_ERROR "the release pipeline is missing required serial phases")
endif()

if(NOT makefile MATCHES "prerelease-hardening: prerelease fuzz-long")
    message(FATAL_ERROR "prerelease-hardening must include the explicit long AFL++ tier")
endif()

if(NOT makefile MATCHES "RELEASE_TIMING_FILE := \\$\\(CURDIR\\)/build/release-timings\\.tsv" OR
   NOT makefile MATCHES "TIMED := ./scripts/run_timed\\.sh")
    message(FATAL_ERROR "release must expose the lifecycle timing output through scripts/run_timed.sh")
endif()
if(NOT makefile MATCHES "test-all: test valgrind fuzz-smoke cross-test gobencher-tests perf-gate")
    message(FATAL_ERROR "test-all is missing a required phase")
endif()
if(makefile MATCHES "run_host_binary\\.sh" OR
   makefile MATCHES "go test -exec" OR
   makefile MATCHES "PSLOG_HOST_EXECUTOR")
    message(FATAL_ERROR "Go host tools must execute normally; only project ELF executables select Bootlin at link time")
endif()
file(READ "${PSLOG_ROOT}/lua/scripts/test_installed_facade.sh" lua_tests)
if(makefile MATCHES "export (LD_LIBRARY_PATH|DYLD_LIBRARY_PATH)" OR
   NOT lua_tests MATCHES "build/lua-runtime/pslog_lua")
    message(FATAL_ERROR "Lua module tests require the local interpreter without runtime environment injection")
endif()
if(NOT makefile MATCHES "valgrind --leak-check=full --track-origins=yes --error-exitcode=1" OR
   makefile MATCHES "run_sysroot_binary\\.sh" OR
   makefile MATCHES "--library-path")
    message(FATAL_ERROR "Valgrind must execute the ELF-pinned Bootlin facade process directly")
endif()
