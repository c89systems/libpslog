cmake_minimum_required(VERSION 3.21)
set(CMAKE_TOOLCHAIN_FILE "${CMAKE_CURRENT_LIST_DIR}/../toolchains/host.cmake" CACHE FILEPATH "")
project(pslog_local_lua C)
include(../pslog_dependencies.cmake)
include(../pslog_local_runtime.cmake)
set(lua_sha256 1c4b4068d67061f2a2231ad2b5422e77acea1487ea9890f6320af614f4373dce)
pslog_acquire_verified_archive(COMPONENT lua
    URL https://www.lua.org/ftp/lua-5.5.1.tar.gz
    SHA256 "${lua_sha256}"
    OUTPUT archive)
# Derive both staging and compilation inputs from the verified Lua archive.
execute_process(COMMAND "${CMAKE_COMMAND}" -E tar tf "${archive}"
    OUTPUT_VARIABLE entries COMMAND_ERROR_IS_FATAL ANY)
string(REPLACE "\n" ";" inputs "${entries}")
list(FILTER inputs INCLUDE REGEX "^[^/]+/src/[^/]+[.][ch]$")
list(TRANSFORM inputs REPLACE "^[^/]+/(src/.*)$" "\\1")
list(REMOVE_ITEM inputs src/luac.c src/onelua.c)
list(SORT inputs)
pslog_stage_dependency_archive(COMPONENT lua ARCHIVE "${archive}" SHA256 "${lua_sha256}"
    REQUIRED_FILES ${inputs} OUTPUT source)
list(FILTER inputs INCLUDE REGEX "[.]c$")
list(REMOVE_ITEM inputs src/lua.c)
list(TRANSFORM inputs PREPEND "${source}/" OUTPUT_VARIABLE sources)
set(source "${source}/src")
add_library(lua STATIC ${sources})
set_target_properties(lua PROPERTIES POSITION_INDEPENDENT_CODE ON)
if(APPLE)
    target_compile_definitions(lua PRIVATE LUA_USE_MACOSX)
else()
    target_compile_definitions(lua PRIVATE LUA_USE_LINUX)
endif()
target_link_libraries(lua PUBLIC ${CMAKE_DL_LIBS} m)
set(interpreters pslog_lua)
if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    find_package(Threads REQUIRED)
    list(APPEND interpreters pslog_lua_stack_test)
endif()
foreach(interpreter IN LISTS interpreters)
    add_executable(${interpreter} "${source}/lua.c")
    target_link_libraries(${interpreter} PRIVATE lua)
    pslog_configure_nonshipped_executable(${interpreter})
    set_target_properties(${interpreter} PROPERTIES ENABLE_EXPORTS ON
        BUILD_RPATH "${CMAKE_CURRENT_LIST_DIR}/../../build/lua-sdk/lib")
endforeach()
if(TARGET pslog_lua_stack_test)
    target_sources(pslog_lua_stack_test PRIVATE ../../tests/debug_worker_stack.c)
    target_link_libraries(pslog_lua_stack_test PRIVATE Threads::Threads)
endif()
install(TARGETS lua ARCHIVE DESTINATION lib)
install(FILES "${source}/lua.h" "${source}/luaconf.h" "${source}/lauxlib.h" "${source}/lualib.h" DESTINATION include)

enable_testing()
get_filename_component(pslog_root "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
set(stage "${pslog_root}/build/lua-host")
set(staged_files "${stage}/include/lua.h" "${stage}/include/luaconf.h"
    "${stage}/include/lauxlib.h" "${stage}/include/lualib.h" "${stage}/lib/liblua.a")
add_custom_command(
    OUTPUT "${stage}/.staged.stamp" ${staged_files}
    COMMAND "${CMAKE_COMMAND}" -E env --unset=DESTDIR
        "${CMAKE_COMMAND}" --install "${CMAKE_BINARY_DIR}" --prefix "${stage}"
    COMMAND "${CMAKE_COMMAND}" -E touch "${stage}/.staged.stamp"
    DEPENDS lua "${source}/lua.h" "${source}/luaconf.h" "${source}/lauxlib.h" "${source}/lualib.h"
    VERBATIM)
add_custom_target(stage-lua DEPENDS ${interpreters} "${stage}/.staged.stamp" ${staged_files})

set(release_sdk_target x86_64-linux-gnu)
add_test(NAME lua_release_artifacts_test
    COMMAND "${CMAKE_COMMAND}" "-DPSLOG_ROOT=${pslog_root}"
        "-DPSLOG_BINARY_DIR=${CMAKE_BINARY_DIR}" "-DPSLOG_TARGET_ID=${release_sdk_target}"
        "-DPSLOG_SDK_BUILD_DIR=${pslog_root}/build/${release_sdk_target}-release"
        -P "${pslog_root}/tests/lua_release_artifacts_test.cmake")
set_tests_properties(lua_release_artifacts_test PROPERTIES TIMEOUT 120)
