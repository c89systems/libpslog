if(NOT DEFINED PSLOG_BINARY_DIR)
    message(FATAL_ERROR "PSLOG_BINARY_DIR is required")
endif()
if(NOT DEFINED PSLOG_ROOT)
    message(FATAL_ERROR "PSLOG_ROOT is required")
endif()
if(NOT DEFINED PSLOG_C_COMPILER OR PSLOG_C_COMPILER STREQUAL "")
    message(FATAL_ERROR "PSLOG_C_COMPILER is required")
endif()
if(NOT DEFINED PSLOG_THREAD_LIBS)
    set(PSLOG_THREAD_LIBS "")
endif()
if(NOT DEFINED PSLOG_C_FLAGS)
    set(PSLOG_C_FLAGS "")
endif()
if(NOT DEFINED PSLOG_EXE_LINKER_FLAGS)
    set(PSLOG_EXE_LINKER_FLAGS "")
endif()
if(NOT DEFINED PSLOG_CROSSCOMPILING)
    set(PSLOG_CROSSCOMPILING FALSE)
endif()
if(NOT DEFINED PSLOG_CROSSCOMPILING_EMULATOR)
    set(PSLOG_CROSSCOMPILING_EMULATOR "")
endif()

set(test_root "${PSLOG_BINARY_DIR}/example-integration-test")
set(example_source "${PSLOG_ROOT}/examples/example.c")
set(library_binary "${test_root}/example-library")
set(single_header_binary "${test_root}/example-single-header")

file(REMOVE_RECURSE "${test_root}")
file(MAKE_DIRECTORY "${test_root}")

if(PSLOG_TEST_STACK_ENV)
    set(example_run_command "${CMAKE_COMMAND}" -E env "${PSLOG_TEST_STACK_ENV}")
elseif(PSLOG_CROSSCOMPILING AND NOT PSLOG_NATIVE_EXECUTION)
    string(REPLACE "|" ";" pslog_cross_emulator "${PSLOG_CROSSCOMPILING_EMULATOR}")
    list(LENGTH pslog_cross_emulator pslog_cross_emulator_len)
    if(pslog_cross_emulator_len EQUAL 0)
        set(skip_execution TRUE)
        message(STATUS "Skipping example execution for cross build without emulator")
    else()
        set(example_run_command ${pslog_cross_emulator})
    endif()
endif()

include("${CMAKE_CURRENT_LIST_DIR}/macos_consumer.cmake")
if(PSLOG_TARGET_ID STREQUAL "arm64-apple-darwin")
    read_macos_build_version("${PSLOG_BUILT_SHARED_LIB}" darwin_sdk_build_version)
endif()

separate_arguments(pslog_thread_libs NATIVE_COMMAND "${PSLOG_THREAD_LIBS}")
separate_arguments(pslog_c_flags NATIVE_COMMAND "${PSLOG_C_FLAGS}")
separate_arguments(pslog_exe_linker_flags NATIVE_COMMAND "${PSLOG_EXE_LINKER_FLAGS}")
list(APPEND pslog_exe_linker_flags ${PSLOG_LOCAL_LINK_OPTIONS})
set(example_compiler ${consumer_environment} "${PSLOG_C_COMPILER}" ${pslog_c_flags} ${sdk_flags})

set(library_compile_command
    ${example_compiler}
    "-I${PSLOG_BINARY_DIR}/generated/include"
    "-I${PSLOG_ROOT}/include"
    "-o" "${library_binary}"
    "${example_source}"
    ${PSLOG_TEST_STACK_SOURCE}
    "${PSLOG_BINARY_DIR}/libpslog.a"
)
list(APPEND library_compile_command ${pslog_thread_libs})
list(APPEND library_compile_command ${pslog_exe_linker_flags})

execute_process(
    COMMAND ${library_compile_command}
    RESULT_VARIABLE library_compile_result
    OUTPUT_VARIABLE library_compile_stdout
    ERROR_VARIABLE library_compile_stderr
)
if(NOT library_compile_result EQUAL 0)
    message(FATAL_ERROR
        "failed to compile examples/example.c against libpslog.a\n"
        "stdout:\n${library_compile_stdout}\n"
        "stderr:\n${library_compile_stderr}")
endif()

assert_macos_consumer_target("${library_binary}")
if(NOT skip_execution)
    execute_process(
        COMMAND ${example_run_command} "${library_binary}"
        RESULT_VARIABLE library_run_result
    )
    if(NOT library_run_result EQUAL 0)
        message(FATAL_ERROR "compiled library-mode example exited with status ${library_run_result}")
    endif()
endif()

set(single_header_compile_command
    ${example_compiler}
    "-DPSLOG_EXAMPLE_SINGLE_HEADER=1"
    "-I${PSLOG_BINARY_DIR}/generated/include"
    "-o" "${single_header_binary}"
    "${example_source}"
    ${PSLOG_TEST_STACK_SOURCE}
)
list(APPEND single_header_compile_command ${pslog_thread_libs})
list(APPEND single_header_compile_command ${pslog_exe_linker_flags})

execute_process(
    COMMAND ${single_header_compile_command}
    RESULT_VARIABLE single_header_compile_result
    OUTPUT_VARIABLE single_header_compile_stdout
    ERROR_VARIABLE single_header_compile_stderr
)
if(NOT single_header_compile_result EQUAL 0)
    message(FATAL_ERROR
        "failed to compile examples/example.c against generated single header\n"
        "stdout:\n${single_header_compile_stdout}\n"
        "stderr:\n${single_header_compile_stderr}")
endif()

assert_macos_consumer_target("${single_header_binary}")
if(NOT skip_execution)
    execute_process(
        COMMAND ${example_run_command} "${single_header_binary}"
        RESULT_VARIABLE single_header_run_result
    )
    if(NOT single_header_run_result EQUAL 0)
        message(FATAL_ERROR "compiled single-header example exited with status ${single_header_run_result}")
    endif()

    # On a 64-bit host the root fits this time format, but a second handle
    # would exceed the family budget. The example must still emit its message.
    string(REPEAT "x" 3692 long_format)
    string(REPEAT "x" 16384 oversized_format)
    foreach(binary IN ITEMS "${library_binary}" "${single_header_binary}")
        execute_process(
            COMMAND "${CMAKE_COMMAND}" -E env "LOG_TIME_FORMAT=${long_format}"
                LOG_DISABLE_TIMESTAMP=true LOG_OUTPUT=stdout ${example_run_command} "${binary}"
            OUTPUT_VARIABLE output RESULT_VARIABLE result)
        if(NOT result STREQUAL "0" OR NOT output MATCHES "logger from env")
            message(FATAL_ERROR "Environment example failed with a long time format: ${binary} (${result})")
        endif()
        execute_process(
            COMMAND "${CMAKE_COMMAND}" -E env "LOG_TIME_FORMAT=${oversized_format}"
                LOG_DISABLE_TIMESTAMP=true LOG_OUTPUT=stdout ${example_run_command} "${binary}"
            OUTPUT_VARIABLE output ERROR_VARIABLE error RESULT_VARIABLE result)
        if(NOT result STREQUAL "0" OR output MATCHES "logger from env"
            OR NOT error MATCHES "Unable to create logger from LOG_ settings")
            message(FATAL_ERROR "Environment example mishandled budget exhaustion: ${binary} (${result})")
        endif()
    endforeach()
endif()

file(REMOVE_RECURSE "${test_root}")
