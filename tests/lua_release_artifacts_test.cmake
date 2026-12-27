foreach(required PSLOG_BINARY_DIR PSLOG_ROOT PSLOG_TARGET_ID PSLOG_SDK_BUILD_DIR)
    if(NOT ${required})
        message(FATAL_ERROR "${required} is required")
    endif()
endforeach()
cmake_policy(SET CMP0007 NEW)


execute_process(
    COMMAND "${PSLOG_ROOT}/lua/scripts/release_version.sh"
    WORKING_DIRECTORY "${PSLOG_ROOT}"
    RESULT_VARIABLE version_result
    OUTPUT_VARIABLE version
)
if(NOT version_result EQUAL 0)
    message(FATAL_ERROR "failed to resolve Lua release version")
endif()
string(STRIP "${version}" version)
set(source_archive "${PSLOG_ROOT}/dist/lua-pslog-${version}.tar.gz")
set(source_rock "${PSLOG_ROOT}/dist/lua-pslog-${version}-1.src.rock")
set(source_root "${PSLOG_BINARY_DIR}/lua-release-artifacts-test/lua-pslog-${version}")
set(extract_root "${PSLOG_BINARY_DIR}/lua-release-artifacts-test")
file(REMOVE_RECURSE "${extract_root}")
file(MAKE_DIRECTORY "${extract_root}")

execute_process(
    COMMAND "${CMAKE_COMMAND}" -E tar xzf "${source_archive}"
    WORKING_DIRECTORY "${extract_root}"
    RESULT_VARIABLE extract_result
    ERROR_VARIABLE extract_error
)
if(NOT extract_result EQUAL 0)
    message(FATAL_ERROR "failed to extract Lua source package: ${extract_error}")
endif()

file(GLOB_RECURSE staged_files RELATIVE "${source_root}" LIST_DIRECTORIES false
    "${source_root}/*")
list(SORT staged_files)
set(expected_files
    LICENSE
    README.md
    RELEASE_MANIFEST
    VERSION
    include/pslog.h
    include/pslog_lua.h
    include/pslog_version.h
    lua/README.md
    lua/examples/basic.lua
    lua/examples/callback.lua
    lua/examples/example.lua
    lua/examples/from_env.lua
    lua/RELEASE_MANIFEST.in
    lua/lua-pslog.rockspec.in
    lua/pslog/init.lua
    lua/scripts/release_version.sh
    lua/scripts/render_release_rockspec.sh
    lua/scripts/stage_release_sources.sh
    lua/src/pslog_lua.c
)
list(SORT expected_files)
if(NOT staged_files STREQUAL expected_files)
    string(JOIN "\n" actual_listing ${staged_files})
    string(JOIN "\n" expected_listing ${expected_files})
    message(FATAL_ERROR
        "Lua source package does not match its explicit minimal manifest\n"
        "actual:\n${actual_listing}\nexpected:\n${expected_listing}")
endif()
include("${PSLOG_ROOT}/tests/check_documentation_links.cmake")
pslog_check_documentation_links("${source_root}" "${source_root}/README.md")
pslog_check_documentation_links("${source_root}" "${source_root}/lua/README.md")

file(READ "${source_root}/RELEASE_MANIFEST" release_manifest)
string(REPLACE "\n" ";" manifest_files "${release_manifest}")
list(REMOVE_ITEM manifest_files "")
list(SORT manifest_files)
if(NOT manifest_files STREQUAL expected_files)
    message(FATAL_ERROR "Lua source package RELEASE_MANIFEST does not match its payload")
endif()
file(READ "${source_root}/VERSION" staged_version)
string(STRIP "${staged_version}" staged_version)
if(NOT staged_version STREQUAL version)
    message(FATAL_ERROR "Lua source package VERSION does not match its artifact version")
endif()

execute_process(
    COMMAND "${CMAKE_COMMAND}" -E tar tf "${source_rock}"
    RESULT_VARIABLE rock_list_result
    OUTPUT_VARIABLE rock_listing
    ERROR_VARIABLE rock_list_error
)
if(NOT rock_list_result EQUAL 0)
    message(FATAL_ERROR "failed to inspect Lua source rock: ${rock_list_error}")
endif()
set(rockspec_name "lua-pslog-${version}-1.rockspec")
if(NOT rock_listing STREQUAL "${rockspec_name}\nlua-pslog-${version}.tar.gz\n")
    message(FATAL_ERROR "Unexpected Lua source rock contents: ${rock_listing}")
endif()
set(rock_extract_root "${extract_root}/source-rock")
file(MAKE_DIRECTORY "${rock_extract_root}")
execute_process(
    COMMAND "${CMAKE_COMMAND}" -E tar xf "${source_rock}"
    WORKING_DIRECTORY "${rock_extract_root}"
    RESULT_VARIABLE rock_extract_result
    ERROR_VARIABLE rock_extract_error
)
if(NOT rock_extract_result EQUAL 0)
    message(FATAL_ERROR "failed to extract Lua source rock: ${rock_extract_error}")
endif()
execute_process(COMMAND "${CMAKE_COMMAND}" -E compare_files
    "${PSLOG_ROOT}/dist/${rockspec_name}" "${rock_extract_root}/${rockspec_name}"
    COMMAND_ERROR_IS_FATAL ANY)
file(STRINGS "${rock_extract_root}/${rockspec_name}" source_url REGEX "^[ \t]*url[ \t]*=")
string(REGEX MATCH "\"([^\"]+)\"" url "${source_url}")
if(NOT CMAKE_MATCH_1 STREQUAL "https://github.com/c89systems/libpslog/releases/download/v${version}/lua-pslog-${version}.tar.gz")
    message(FATAL_ERROR "Lua rockspec does not reference its public release archive: ${source_url}")
endif()
file(SHA256 "${source_archive}" source_archive_sha256)
file(SHA256 "${rock_extract_root}/lua-pslog-${version}.tar.gz" embedded_archive_sha256)
if(NOT source_archive_sha256 STREQUAL embedded_archive_sha256)
    message(FATAL_ERROR "Lua source rock does not contain the staged Lua source package")
endif()

set(sdk_name "libpslog-${version}-${PSLOG_TARGET_ID}")
execute_process(
    COMMAND "${CMAKE_COMMAND}" -E tar xf "${PSLOG_ROOT}/dist/${sdk_name}.tar.gz"
    WORKING_DIRECTORY "${extract_root}"
    RESULT_VARIABLE sdk_extract_result
    ERROR_VARIABLE sdk_extract_error
)
if(NOT sdk_extract_result EQUAL 0)
    message(FATAL_ERROR "failed to extract interop SDK: ${sdk_extract_error}")
endif()

file(STRINGS "${PSLOG_SDK_BUILD_DIR}/CMakeCache.txt" compiler_line
    REGEX "^CMAKE_C_COMPILER:[^=]+=" LIMIT_COUNT 1)
string(REGEX REPLACE "^[^=]+=" "" compiler "${compiler_line}")
execute_process(COMMAND test -x "${compiler}" RESULT_VARIABLE compiler_executable)
if(NOT IS_ABSOLUTE "${compiler}" OR IS_DIRECTORY "${compiler}" OR NOT compiler_executable STREQUAL "0")
    message(FATAL_ERROR "Lua source rock requires an executable CMAKE_C_COMPILER from ${PSLOG_SDK_BUILD_DIR}/CMakeCache.txt: '${compiler}'")
endif()

execute_process(COMMAND bash "${PSLOG_ROOT}/lua/scripts/resolve_luarocks.sh" "$ENV{LUA_ROCKS}"
    OUTPUT_VARIABLE PSLOG_LUA_ROCKS OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
file(MAKE_DIRECTORY "${rock_extract_root}/unpack")
set(rock_command "${CMAKE_COMMAND}" -E env "TMPDIR=${extract_root}" "${PSLOG_LUA_ROCKS}")
execute_process(COMMAND ${rock_command} unpack "${source_rock}"
    WORKING_DIRECTORY "${rock_extract_root}/unpack" COMMAND_ERROR_IS_FATAL ANY)
set(rock_build_dir "${rock_extract_root}/unpack/lua-pslog-${version}-1/lua-pslog-${version}")
set(unpacked_rockspec "${rock_build_dir}/lua-pslog-${version}-1.rockspec")
set(rock_tree "${extract_root}/installed-rock")
execute_process(COMMAND ${rock_command} make --tree "${rock_tree}" "${unpacked_rockspec}"
    "CC=${compiler}" "LD=${compiler}"
    "LUA_INCDIR=${PSLOG_ROOT}/build/lua-host/include"
    "LIBPSLOG_INCDIR=${extract_root}/${sdk_name}/include"
    "LIBPSLOG_LIBDIR=${extract_root}/${sdk_name}/lib"
    WORKING_DIRECTORY "${rock_build_dir}" COMMAND_ERROR_IS_FATAL ANY)
execute_process(COMMAND "${CMAKE_COMMAND}" -E compare_files
    "${source_root}/include/pslog_lua.h" "${rock_tree}/share/lua/5.5/pslog_lua.h"
    RESULT_VARIABLE header_result)
if(NOT header_result STREQUAL "0")
    message(FATAL_ERROR "Lua source rock did not install its shipped pslog_lua.h under ${rock_tree}/share/lua/5.5")
endif()
execute_process(COMMAND "${PSLOG_ROOT}/lua/scripts/check_binding_boundary.sh"
    "${PSLOG_SDK_BUILD_DIR}" "${rock_tree}" "${extract_root}/${sdk_name}/include/pslog.h"
    COMMAND_ERROR_IS_FATAL ANY)

# Exercise packaged headers and facade source, rather than just archive names.
execute_process(
    COMMAND "${PSLOG_ROOT}/lua/scripts/run_interop_embedder_test.sh"
        "${PSLOG_SDK_BUILD_DIR}" "${version}" "${rock_tree}"
        "${extract_root}/${sdk_name}" "${source_root}"
    WORKING_DIRECTORY "${PSLOG_ROOT}"
    RESULT_VARIABLE consumer_result
    OUTPUT_VARIABLE consumer_output
    ERROR_VARIABLE consumer_error
)
if(NOT consumer_result EQUAL 0)
    message(FATAL_ERROR
        "packaged Lua interop consumers failed\n${consumer_output}${consumer_error}")
endif()

file(REMOVE_RECURSE "${extract_root}")
