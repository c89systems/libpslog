cmake_minimum_required(VERSION 3.21)

if(NOT DEFINED PSLOG_CROSSCOMPILING)
    set(PSLOG_CROSSCOMPILING FALSE)
endif()

set(archive_name "libpslog-${PSLOG_VERSION}-${PSLOG_TARGET_ID}.tar.gz")
string(REGEX MATCH "^[0-9]+\\.[0-9]+\\.[0-9]+" PSLOG_NUMERIC_VERSION "${PSLOG_VERSION}")
if(PSLOG_NUMERIC_VERSION MATCHES "^([0-9]+)\\.([0-9]+)\\.[0-9]+$")
    set(pslog_major "${CMAKE_MATCH_1}")
    set(pslog_minor "${CMAKE_MATCH_2}")
    set(pslog_minimum "${pslog_major}.${pslog_minor}.0")
    if(pslog_minor GREATER 0)
        math(EXPR older_minor "${pslog_minor} - 1")
        set(pslog_older_baseline "${pslog_major}.${older_minor}.0")
    endif()
endif()
if("$ENV{PSLOG_VERIFY_DIST_SDK}" STREQUAL "1")
    set(archive "${PSLOG_ROOT}/dist/${archive_name}")
else()
    set(package_work "${PSLOG_BINARY_DIR}/sdk-archive-test")
    file(REMOVE_RECURSE "${package_work}")
    set(archive "${package_work}/${archive_name}")
    set(package_command "${CMAKE_COMMAND}"
        "-DPSLOG_ROOT=${PSLOG_ROOT}"
        "-DPSLOG_BINARY_DIR=${PSLOG_BINARY_DIR}"
        "-DPSLOG_VERSION=${PSLOG_VERSION}"
        "-DPSLOG_TARGET_ID=${PSLOG_TARGET_ID}"
        "-DPSLOG_STATIC_LIB_NAME=${PSLOG_STATIC_LIB_NAME}"
        "-DPSLOG_SHARED_LIB_NAME=${PSLOG_SHARED_LIB_NAME}"
        "-DPSLOG_TARGET_TOOL_DISCOVERY=${PSLOG_TARGET_TOOL_DISCOVERY}"
        "-DPSLOG_ARCHIVE_DIR=${package_work}"
        -P "${PSLOG_ROOT}/cmake/package_archive.cmake")
    execute_process(COMMAND "${CMAKE_COMMAND}" -E env "DESTDIR=${package_work}/redirect"
        ${package_command} RESULT_VARIABLE redirected_result ERROR_VARIABLE redirected_error)
    if(redirected_result EQUAL 0 OR EXISTS "${package_work}/redirect" OR
       NOT redirected_error MATCHES "requires DESTDIR unset")
        message(FATAL_ERROR "archive staging accepted a redirected install: ${redirected_error}")
    endif()
    execute_process(COMMAND ${package_command} COMMAND_ERROR_IS_FATAL ANY)
    file(SHA256 "${archive}" digest)
    file(COPY_FILE "${archive}" "${package_work}/first.tar.gz")
    # Check the real strip tool and changing staging mtimes, independently of
    # the deterministic tar fixture. This test never replaces shipping bytes.
    execute_process(COMMAND "${CMAKE_COMMAND}" -E sleep 1.1)
    execute_process(COMMAND ${package_command} COMMAND_ERROR_IS_FATAL ANY)
    file(SHA256 "${archive}" repeated_digest)
    if(NOT digest STREQUAL repeated_digest)
        message(FATAL_ERROR "unchanged SDK inputs produced different archive bytes")
    endif()
    file(WRITE "${package_work}/CHECKSUMS" "${digest}  ${archive_name}\n")
endif()


function(assert_consumer_runtime binary)
    if(NOT PSLOG_NATIVE_EXECUTION OR NOT PSLOG_BOOTLIN_INTERPRETER)
        return()
    endif()
    execute_process(COMMAND "${PSLOG_READELF}" -l -d "${binary}"
        OUTPUT_VARIABLE metadata COMMAND_ERROR_IS_FATAL ANY)
    string(REGEX MATCH "Requesting program interpreter: ([^]]+)" match "${metadata}")
    if(NOT CMAKE_MATCH_1 STREQUAL PSLOG_BOOTLIN_INTERPRETER OR NOT metadata MATCHES "\\(RPATH\\)")
        message(FATAL_ERROR "SDK verification consumer lacks private Bootlin runtime metadata: ${binary}")
    endif()
    execute_process(COMMAND "${PSLOG_BOOTLIN_INTERPRETER}" --list "${binary}"
        OUTPUT_VARIABLE objects COMMAND_ERROR_IS_FATAL ANY)
    string(REGEX MATCHALL "=> /[^ \n]+" paths "${objects}")
    foreach(path IN LISTS paths)
        string(REPLACE "=> " "" path "${path}")
        string(FIND "${path}" "${PSLOG_BOOTLIN_ROOT}/" runtime_match)
        string(FIND "${path}" "${extracted_package_root}/lib/" sdk_match)
        if(NOT runtime_match EQUAL 0 AND NOT sdk_match EQUAL 0)
            message(FATAL_ERROR "SDK verification consumer loaded an unexpected library: ${path}")
        endif()
    endforeach()
endfunction()

function(assert_archive_layout archive_path)
    if(NOT EXISTS "${archive_path}")
        message(FATAL_ERROR "missing archive: ${archive_path}")
    endif()

    execute_process(
        COMMAND "${CMAKE_COMMAND}" -E tar tf "${archive_path}"
        RESULT_VARIABLE tar_result
        OUTPUT_VARIABLE archive_listing
    )
    if(NOT tar_result EQUAL 0)
        message(FATAL_ERROR "failed to list archive contents: ${archive_path}")
    endif()

    get_filename_component(archive_filename "${archive_path}" NAME)
    string(REGEX REPLACE "\\.tar\\.gz$" "" archive_root "${archive_filename}")
    string(REPLACE "." "\\." archive_root_regex "${archive_root}")

    if(archive_listing MATCHES "(^|\n)\\./")
        message(FATAL_ERROR "archive contains entries starting with ./: ${archive_path}")
    endif()
    if(NOT archive_listing MATCHES "(^|\n)${archive_root_regex}/")
        message(FATAL_ERROR "archive entries do not start with ${archive_root}: ${archive_path}")
    endif()
    if(archive_listing MATCHES "(^|\n)(include|lib|share)/")
        message(FATAL_ERROR "archive contains bare top-level entries instead of ${archive_root}/: ${archive_path}")
    endif()

    if(NOT archive_listing MATCHES "(^|\n)${archive_root_regex}/share/doc/libpslog/LICENSE(\n|$)")
        message(FATAL_ERROR "archive missing share/doc/libpslog/LICENSE: ${archive_path}")
    endif()
    if(NOT archive_listing MATCHES "(^|\n)${archive_root_regex}/share/doc/libpslog/README.md(\n|$)")
        message(FATAL_ERROR "archive missing share/doc/libpslog/README.md: ${archive_path}")
    endif()
    if(NOT archive_listing MATCHES "(^|\n)${archive_root_regex}/include/pslog.h(\n|$)")
        message(FATAL_ERROR "archive missing include/pslog.h: ${archive_path}")
    endif()
    if(archive_listing MATCHES "(^|\n)${archive_root_regex}/include/pslog_lua.h(\n|$)")
        message(FATAL_ERROR "C binary SDK unexpectedly contains Lua adapter header include/pslog_lua.h: ${archive_path}")
    endif()
    if(NOT archive_listing MATCHES "(^|\n)${archive_root_regex}/include/pslog_version.h(\n|$)")
        message(FATAL_ERROR "archive missing include/pslog_version.h: ${archive_path}")
    endif()
    if(NOT archive_listing MATCHES "(^|\n)${archive_root_regex}/lib/pkgconfig/pslog\\.pc(\n|$)")
        message(FATAL_ERROR "archive missing pkg-config metadata lib/pkgconfig/pslog.pc: ${archive_path}")
    endif()
    if(NOT archive_listing MATCHES "(^|\n)${archive_root_regex}/lib/cmake/pslog/pslogConfig\\.cmake(\n|$)")
        message(FATAL_ERROR "archive missing CMake package config lib/cmake/pslog/pslogConfig.cmake: ${archive_path}")
    endif()
    if(NOT archive_listing MATCHES "(^|\n)${archive_root_regex}/lib/cmake/pslog/pslogConfigVersion\\.cmake(\n|$)")
        message(FATAL_ERROR "archive missing CMake package version config lib/cmake/pslog/pslogConfigVersion.cmake: ${archive_path}")
    endif()
    string(REPLACE "." "\\." shared_lib_regex "${PSLOG_SHARED_LIB_NAME}")
    if(NOT archive_listing MATCHES "(^|\n)${archive_root_regex}/lib/${shared_lib_regex}(\n|$)")
        message(FATAL_ERROR "archive missing shared library lib/${PSLOG_SHARED_LIB_NAME}: ${archive_path}")
    endif()
    if(DEFINED PSLOG_SHARED_LINK_NAME
       AND NOT PSLOG_SHARED_LINK_NAME STREQUAL ""
       AND NOT PSLOG_SHARED_LINK_NAME STREQUAL PSLOG_SHARED_LIB_NAME)
        string(REPLACE "." "\\." shared_link_regex "${PSLOG_SHARED_LINK_NAME}")
        if(NOT archive_listing MATCHES "(^|\n)${archive_root_regex}/lib/${shared_link_regex}(\n|$)")
            message(FATAL_ERROR "archive missing shared-library linker entry lib/${PSLOG_SHARED_LINK_NAME}: ${archive_path}")
        endif()
    endif()
    string(REPLACE "." "\\." static_lib_regex "${PSLOG_STATIC_LIB_NAME}")
    if(NOT archive_listing MATCHES "(^|\n)${archive_root_regex}/lib/${static_lib_regex}(\n|$)")
        message(FATAL_ERROR "archive missing static library lib/${PSLOG_STATIC_LIB_NAME}: ${archive_path}")
    endif()
    if(archive_listing MATCHES "(^|\n)${archive_root_regex}/share/libpslog(/|\n|$)")
        message(FATAL_ERROR "archive still contains legacy share/libpslog path: ${archive_path}")
    endif()
    if(archive_listing MATCHES "(^|\n)${archive_root_regex}/share/doc/libpslog/demo.gif(\n|$)")
        message(FATAL_ERROR "archive unexpectedly contains share/doc/libpslog/demo.gif: ${archive_path}")
    endif()
    if(archive_listing MATCHES "(^|\n)${archive_root_regex}/share/doc/libpslog/elevatorpitch.gif(\n|$)")
        message(FATAL_ERROR "archive unexpectedly contains share/doc/libpslog/elevatorpitch.gif: ${archive_path}")
    endif()
    if(DEFINED PSLOG_SHARED_SONAME
       AND NOT PSLOG_SHARED_SONAME STREQUAL ""
       AND NOT PSLOG_SHARED_SONAME STREQUAL PSLOG_SHARED_LIB_NAME
        AND archive_path STREQUAL archive)
        string(REPLACE "." "\\." shared_soname_regex "${PSLOG_SHARED_SONAME}")
        if(NOT archive_listing MATCHES "(^|\n)${archive_root_regex}/lib/${shared_soname_regex}(\n|$)")
            message(FATAL_ERROR "archive missing shared-library SONAME entry lib/${PSLOG_SHARED_SONAME}: ${archive_path}")
        endif()
    endif()

    file(READ "${archive_path}" archive_xfl HEX OFFSET 8 LIMIT 1)
    string(TOLOWER "${archive_xfl}" archive_xfl)
    if(NOT archive_xfl STREQUAL "02")
        message(FATAL_ERROR "archive is not using gzip maximum compression header: ${archive_path}")
    endif()

    set(extract_root "${PSLOG_BINARY_DIR}/package-archive-metadata-test/${archive_root}")
    file(REMOVE_RECURSE "${extract_root}")
    file(MAKE_DIRECTORY "${extract_root}")
    execute_process(
        COMMAND "${CMAKE_COMMAND}" -E tar xzf "${archive_path}"
        WORKING_DIRECTORY "${extract_root}"
        RESULT_VARIABLE extract_result
    )
    if(NOT extract_result EQUAL 0)
        message(FATAL_ERROR "failed to extract archive for metadata checks: ${archive_path}")
    endif()

    set(extracted_package_root "${extract_root}/${archive_root}")
    set(shared_lib "${extracted_package_root}/lib/${PSLOG_SHARED_LIB_NAME}")
    set(static_lib "${extracted_package_root}/lib/${PSLOG_STATIC_LIB_NAME}")
    set(expected_files include/pslog.h include/pslog_version.h
        lib/pkgconfig/pslog.pc lib/cmake/pslog/pslogConfig.cmake
        lib/cmake/pslog/pslogConfigVersion.cmake lib/cmake/pslog/pslogConfigVersionCore.cmake
        "lib/${PSLOG_SHARED_LIB_NAME}" "lib/${PSLOG_SHARED_LINK_NAME}"
        "lib/${PSLOG_SHARED_SONAME}" "lib/${PSLOG_STATIC_LIB_NAME}"
        share/doc/libpslog/LICENSE share/doc/libpslog/README.md share/doc/libpslog/example.c)
    list(REMOVE_DUPLICATES expected_files)
    list(SORT expected_files)
    file(GLOB_RECURSE actual_files RELATIVE "${extracted_package_root}"
        LIST_DIRECTORIES false "${extracted_package_root}/*" "${extracted_package_root}/.*")
    if(NOT actual_files STREQUAL expected_files)
        message(FATAL_ERROR "SDK archive layout differs from the declared install payload: ${actual_files}")
    endif()
    if(PSLOG_TARGET_ID STREQUAL "arm64-apple-darwin")
        if(NOT PSLOG_SHARED_SONAME STREQUAL "libpslog.${PSLOG_ABI_VERSION}.dylib")
            message(FATAL_ERROR "SDK archive has unexpected Darwin ABI filename: ${PSLOG_SHARED_SONAME}")
        endif()
        execute_process(COMMAND "${PSLOG_TARGET_TOOL_DISCOVERY}"
            --build-dir "${PSLOG_BINARY_DIR}" --target-id "${PSLOG_TARGET_ID}" --format cmake
            OUTPUT_VARIABLE tool_discovery_output COMMAND_ERROR_IS_FATAL ANY)
        cmake_language(EVAL CODE "${tool_discovery_output}")
        execute_process(COMMAND "${PSLOG_DISCOVERED_OTOOL}" -hv "${shared_lib}" "${static_lib}"
            OUTPUT_VARIABLE headers COMMAND_ERROR_IS_FATAL ANY)
        string(REGEX MATCHALL "MH_MAGIC[^\n]*" machines "${headers}")
        set(expected_machine "ARM64")
        execute_process(COMMAND "${PSLOG_DISCOVERED_OTOOL}" -D "${shared_lib}"
            OUTPUT_VARIABLE identity COMMAND_ERROR_IS_FATAL ANY)
        string(FIND "${identity}" "\n@rpath/${PSLOG_SHARED_SONAME}\n" soname_offset)
    elseif(PSLOG_TARGET_ID MATCHES "linux")
        if(NOT PSLOG_SHARED_SONAME STREQUAL "libpslog.so.${PSLOG_ABI_VERSION}")
            message(FATAL_ERROR "SDK archive has unexpected ELF ABI filename: ${PSLOG_SHARED_SONAME}")
        endif()
        execute_process(COMMAND "${PSLOG_READELF}" -h "${shared_lib}" "${static_lib}"
            OUTPUT_VARIABLE headers COMMAND_ERROR_IS_FATAL ANY)
        string(REGEX MATCHALL "Machine:[^\n]*" machines "${headers}")
        if(PSLOG_TARGET_ID MATCHES "^x86_64")
            set(expected_machine "Advanced Micro Devices X86-64$")
        elseif(PSLOG_TARGET_ID MATCHES "^aarch64")
            set(expected_machine "AArch64$")
        else()
            set(expected_machine "ARM$")
        endif()
        execute_process(COMMAND "${PSLOG_READELF}" -d "${shared_lib}"
            OUTPUT_VARIABLE identity COMMAND_ERROR_IS_FATAL ANY)
        string(FIND "${identity}" "[${PSLOG_SHARED_SONAME}]" soname_offset)
    endif()
    if(DEFINED expected_machine)
        if(NOT machines OR soname_offset LESS 0)
            message(FATAL_ERROR "SDK archive is missing target machine or library identity: ${archive_path}")
        endif()
        foreach(machine IN LISTS machines)
            if(NOT machine MATCHES "${expected_machine}")
                message(FATAL_ERROR "SDK archive has unexpected target machine: ${machine}")
            endif()
        endforeach()
    endif()
    execute_process(COMMAND "${CMAKE_COMMAND}"
        "-DPSLOG_PUBLIC_HEADER=${extracted_package_root}/include/pslog.h"
        "-DPSLOG_SHARED_LIB=${shared_lib}" "-DPSLOG_NM=${PSLOG_NM}"
        -P "${PSLOG_ROOT}/tests/public_symbol_visibility_test.cmake" COMMAND_ERROR_IS_FATAL ANY)
    include("${PSLOG_ROOT}/tests/check_documentation_links.cmake")
    pslog_check_documentation_links("${extracted_package_root}"
        "${extracted_package_root}/share/doc/libpslog/README.md")
    file(READ "${extracted_package_root}/lib/pkgconfig/pslog.pc" pkg_config_text)
    if(NOT pkg_config_text MATCHES "Name: pslog")
        message(FATAL_ERROR "pkg-config metadata has wrong package name: ${archive_path}")
    endif()
    if(NOT pkg_config_text MATCHES "Version: ${PSLOG_VERSION}")
        message(FATAL_ERROR "pkg-config metadata has wrong version: ${archive_path}")
    endif()
    if(NOT pkg_config_text MATCHES "Libs: -L\\$\\{libdir\\} -lpslog")
        message(FATAL_ERROR "pkg-config metadata does not link libpslog: ${archive_path}")
    endif()
    if(NOT pkg_config_text MATCHES "Cflags: -I\\$\\{includedir\\}")
        message(FATAL_ERROR "pkg-config metadata does not expose the include directory: ${archive_path}")
    endif()
    if(EXISTS "${extracted_package_root}/include/pslog_lua.h")
        message(FATAL_ERROR "C binary SDK extracted tree unexpectedly contains Lua adapter header: ${archive_path}")
    endif()

    file(READ "${extracted_package_root}/lib/cmake/pslog/pslogConfig.cmake" cmake_config_text)
    if(NOT cmake_config_text MATCHES "add_library\\(pslog::pslog_shared UNKNOWN IMPORTED\\)")
        message(FATAL_ERROR "CMake package config is missing pslog::pslog_shared imported target: ${archive_path}")
    endif()
    if(NOT cmake_config_text MATCHES "add_library\\(pslog::pslog_static STATIC IMPORTED\\)")
        message(FATAL_ERROR "CMake package config is missing pslog::pslog_static imported target: ${archive_path}")
    endif()
    if(NOT cmake_config_text MATCHES "add_library\\(pslog::pslog INTERFACE IMPORTED\\)")
        message(FATAL_ERROR "CMake package config is missing default pslog::pslog target: ${archive_path}")
    endif()
    string(REPLACE "." "\\." shared_lib_regex "${PSLOG_SHARED_LIB_NAME}")
    if(NOT cmake_config_text MATCHES "IMPORTED_LOCATION \"\\$\\{_PSLOG_PREFIX\\}/lib/${shared_lib_regex}\"")
        message(FATAL_ERROR "CMake package config points at the wrong shared library: ${archive_path}")
    endif()
    string(REPLACE "." "\\." static_lib_regex "${PSLOG_STATIC_LIB_NAME}")
    if(NOT cmake_config_text MATCHES "IMPORTED_LOCATION \"\\$\\{_PSLOG_PREFIX\\}/lib/${static_lib_regex}\"")
        message(FATAL_ERROR "CMake package config points at the wrong static library: ${archive_path}")
    endif()
    if(NOT cmake_config_text MATCHES "INTERFACE_INCLUDE_DIRECTORIES \"\\$\\{_PSLOG_PREFIX\\}/include\"")
        message(FATAL_ERROR "CMake package config does not expose the include directory: ${archive_path}")
    endif()

    file(READ "${extracted_package_root}/lib/cmake/pslog/pslogConfigVersion.cmake" cmake_version_text)
    if(NOT cmake_version_text MATCHES "set\\(PACKAGE_VERSION \"${PSLOG_VERSION}\"\\)")
        message(FATAL_ERROR "CMake package version config has wrong version: ${archive_path}")
    endif()

    set(cmake_consumer_root "${PSLOG_BINARY_DIR}/package-archive-cmake-consumer-test")
    set(cmake_consumer_build "${cmake_consumer_root}/build")
    file(REMOVE_RECURSE "${cmake_consumer_root}")
    file(MAKE_DIRECTORY "${cmake_consumer_root}")
    file(WRITE "${cmake_consumer_root}/CMakeLists.txt"
"cmake_minimum_required(VERSION 3.21)
project(pslog_package_consumer C)
list(APPEND CMAKE_FIND_ROOT_PATH \"${extracted_package_root}\")
find_package(pslog 999999.0.0 CONFIG QUIET PATHS \"${extracted_package_root}\" NO_DEFAULT_PATH)
if(pslog_FOUND)
    message(FATAL_ERROR \"accepted an incompatible pslog version\")
endif()
if(NOT \"${pslog_older_baseline}\" STREQUAL \"\")
    find_package(pslog ${pslog_older_baseline} CONFIG QUIET PATHS \"${extracted_package_root}\" NO_DEFAULT_PATH)
    if(pslog_FOUND)
        message(FATAL_ERROR \"accepted pslog from a different minor release\")
    endif()
endif()
find_package(pslog ${pslog_minimum} CONFIG REQUIRED)
add_executable(pslog_package_consumer main.c \"${PSLOG_TEST_STACK_SOURCE}\")
target_link_libraries(pslog_package_consumer PRIVATE pslog::pslog)
target_compile_options(pslog_package_consumer PRIVATE -std=c89 -Wall -Wextra -Wpedantic -Werror)
include(\"${PSLOG_ROOT}/cmake/pslog_local_runtime.cmake\")
pslog_configure_nonshipped_executable(pslog_package_consumer)
add_executable(pslog_package_static main.c \"${PSLOG_TEST_STACK_SOURCE}\")
target_link_libraries(pslog_package_static PRIVATE pslog::pslog_static)
target_compile_options(pslog_package_static PRIVATE -std=c89 -Wall -Wextra -Wpedantic -Werror)
pslog_configure_nonshipped_executable(pslog_package_static)
separate_arguments(local_link_flags NATIVE_COMMAND \"\${PSLOG_PRODUCER_EXE_LINKER_FLAGS}\")
target_link_options(pslog_package_consumer PRIVATE \${local_link_flags})
target_link_options(pslog_package_static PRIVATE \${local_link_flags})
add_executable(pslog_packaged_example \"${extracted_package_root}/share/doc/libpslog/example.c\" \"${PSLOG_TEST_STACK_SOURCE}\")
target_link_libraries(pslog_packaged_example PRIVATE pslog::pslog_static)
pslog_configure_nonshipped_executable(pslog_packaged_example)
target_link_options(pslog_packaged_example PRIVATE \${local_link_flags})
")
    file(WRITE "${cmake_consumer_root}/main.c"
"#include <pslog.h>

int main(void) {
    pslog_config config;
    pslog_default_config(&config);
    return config.mode == PSLOG_MODE_CONSOLE ? 0 : 1;
}
")

    set(cmake_consumer_configure_args
        -DCMAKE_PREFIX_PATH=${extracted_package_root}
        -DCMAKE_C_COMPILER=${PSLOG_C_COMPILER}
        -DPSLOG_ALLOW_HOST_COMPILER=${PSLOG_ALLOW_HOST_COMPILER}
        "-DPSLOG_PRODUCER_EXE_LINKER_FLAGS:STRING=${PSLOG_EXE_LINKER_FLAGS}"
    )
    if(DEFINED PSLOG_TOOLCHAIN_FILE AND NOT PSLOG_TOOLCHAIN_FILE STREQUAL "")
        list(APPEND cmake_consumer_configure_args
            -DCMAKE_TOOLCHAIN_FILE=${PSLOG_TOOLCHAIN_FILE})
    endif()
    execute_process(
        COMMAND "${CMAKE_COMMAND}" -S "${cmake_consumer_root}" -B "${cmake_consumer_build}"
                ${cmake_consumer_configure_args}
        RESULT_VARIABLE cmake_consumer_configure_result
        OUTPUT_VARIABLE cmake_consumer_configure_stdout
        ERROR_VARIABLE cmake_consumer_configure_stderr
    )
    if(NOT cmake_consumer_configure_result EQUAL 0)
        message(FATAL_ERROR
            "failed to configure CMake consumer against archive metadata: ${archive_path}\n"
            "stdout:\n${cmake_consumer_configure_stdout}\n"
            "stderr:\n${cmake_consumer_configure_stderr}")
    endif()
    if(PSLOG_ALLOW_HOST_COMPILER)
        file(STRINGS "${cmake_consumer_build}/CMakeCache.txt" consumer_compiler_line
            REGEX "^CMAKE_C_COMPILER:[^=]*=")
        string(REGEX REPLACE "^[^=]+=" "" consumer_compiler "${consumer_compiler_line}")
        file(REAL_PATH "${PSLOG_C_COMPILER}" expected_compiler)
        file(REAL_PATH "${consumer_compiler}" configured_compiler)
        if(NOT configured_compiler STREQUAL expected_compiler)
            message(FATAL_ERROR
                "Package consumer did not retain the host compiler override: "
                "expected ${expected_compiler}, got ${configured_compiler}")
        endif()
    endif()

    execute_process(
        COMMAND "${CMAKE_COMMAND}" --build "${cmake_consumer_build}"
        RESULT_VARIABLE cmake_consumer_build_result
        OUTPUT_VARIABLE cmake_consumer_build_stdout
        ERROR_VARIABLE cmake_consumer_build_stderr
    )
    if(NOT cmake_consumer_build_result EQUAL 0)
        message(FATAL_ERROR
            "failed to build CMake consumer against archive metadata: ${archive_path}\n"
            "stdout:\n${cmake_consumer_build_stdout}\n"
            "stderr:\n${cmake_consumer_build_stderr}")
    endif()

    string(REPLACE "|" ";" runner "${PSLOG_CROSSCOMPILING_EMULATOR}")
    if(PSLOG_TEST_STACK_ENV)
        set(runner "${CMAKE_COMMAND}" -E env "${PSLOG_TEST_STACK_ENV}")
    endif()
    if(NOT PSLOG_CROSSCOMPILING OR PSLOG_NATIVE_EXECUTION OR runner)
        foreach(binary pslog_package_consumer pslog_package_static pslog_packaged_example)
            assert_consumer_runtime("${cmake_consumer_build}/${binary}")
            execute_process(COMMAND ${runner} "${cmake_consumer_build}/${binary}" RESULT_VARIABLE run_result)
            if(NOT run_result EQUAL 0)
                message(FATAL_ERROR "Installed SDK consumer failed: ${binary}: ${run_result}")
            endif()
        endforeach()
    endif()
    separate_arguments(local_flags NATIVE_COMMAND "${PSLOG_EXE_LINKER_FLAGS}")
    list(APPEND local_flags ${PSLOG_LOCAL_LINK_OPTIONS})
    find_program(PKG_CONFIG_BIN NAMES pkg-config REQUIRED)
    foreach(linkage shared static)
        set(pkg_options "")
        if(linkage STREQUAL "static")
            set(pkg_options --static)
        endif()
        set(pkg_consumer "${cmake_consumer_root}/pkg-config-${linkage}")
        execute_process(
            COMMAND "${CMAKE_COMMAND}" -E env
                    "PKG_CONFIG_PATH=" "PKG_CONFIG_LIBDIR=${extracted_package_root}/lib/pkgconfig"
                    "${PKG_CONFIG_BIN}" ${pkg_options} --cflags --libs pslog
            RESULT_VARIABLE pkg_config_result
            OUTPUT_VARIABLE pkg_config_flags
            ERROR_VARIABLE pkg_config_stderr
            OUTPUT_STRIP_TRAILING_WHITESPACE
        )
        if(NOT pkg_config_result EQUAL 0)
            message(FATAL_ERROR
                "pkg-config could not resolve pslog metadata: ${archive_path}\n"
                "stderr:\n${pkg_config_stderr}")
        endif()

        separate_arguments(pkg_config_compile_flags NATIVE_COMMAND "${pkg_config_flags}")
        if(linkage STREQUAL "static")
            if(NOT "-pthread" IN_LIST pkg_config_compile_flags)
                message(FATAL_ERROR "pkg-config --static omitted the SDK's thread flags: ${archive_path}")
            endif()
            # Explicitly select the archive when the SDK also includes a shared library.
            list(TRANSFORM pkg_config_compile_flags REPLACE "^-lpslog$" "${static_lib}")
        endif()
        execute_process(
            COMMAND "${PSLOG_C_COMPILER}" -std=c89 -Wall -Wextra -Wpedantic -Werror -o "${pkg_consumer}"
                    "${cmake_consumer_root}/main.c" ${PSLOG_TEST_STACK_SOURCE} ${pkg_config_compile_flags}
                    ${local_flags} "-Wl,-rpath,${extracted_package_root}/lib"
            RESULT_VARIABLE pkg_config_compile_result
            OUTPUT_VARIABLE pkg_config_compile_stdout
            ERROR_VARIABLE pkg_config_compile_stderr
        )
        if(NOT pkg_config_compile_result EQUAL 0)
            message(FATAL_ERROR
                "failed to compile pkg-config consumer against archive metadata: ${archive_path}\n"
                "stdout:\n${pkg_config_compile_stdout}\n"
                "stderr:\n${pkg_config_compile_stderr}")
        endif()
        if(NOT PSLOG_CROSSCOMPILING OR PSLOG_NATIVE_EXECUTION OR runner)
            assert_consumer_runtime("${pkg_consumer}")
            execute_process(COMMAND ${runner} "${pkg_consumer}" RESULT_VARIABLE result)
            if(NOT result EQUAL 0)
                message(FATAL_ERROR "pkg-config SDK consumer failed: ${result}")
            endif()
        endif()
    endforeach()
endfunction()

assert_archive_layout("${archive}")
