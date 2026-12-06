if(NOT DEFINED PSLOG_ROOT)
    message(FATAL_ERROR "PSLOG_ROOT is required")
endif()

find_program(PSLOG_GIT_BIN NAMES git)
if(NOT PSLOG_GIT_BIN)
    message(FATAL_ERROR "git is required for version resolution tests")
endif()

unset(ENV{PSLOG_VERSION_OVERRIDE})

set(test_root "${PSLOG_BINARY_DIR}/version-resolution-test")
set(repo_dir "${test_root}/repo")
set(tagged_output "${test_root}/tagged.txt")
set(untagged_output "${test_root}/untagged.txt")

file(REMOVE_RECURSE "${test_root}")
file(MAKE_DIRECTORY "${repo_dir}")
file(WRITE "${repo_dir}/README.md" "version test\n")

execute_process(
    COMMAND "${PSLOG_GIT_BIN}" init
    WORKING_DIRECTORY "${repo_dir}"
    RESULT_VARIABLE git_init_result
    OUTPUT_QUIET
    ERROR_QUIET
)
if(NOT git_init_result EQUAL 0)
    message(FATAL_ERROR "failed to initialize temporary git repository")
endif()

execute_process(
    COMMAND "${PSLOG_GIT_BIN}" config user.email test@example.com
    WORKING_DIRECTORY "${repo_dir}"
    RESULT_VARIABLE git_email_result
    OUTPUT_QUIET
    ERROR_QUIET
)
if(NOT git_email_result EQUAL 0)
    message(FATAL_ERROR "failed to configure temporary git email")
endif()

execute_process(
    COMMAND "${PSLOG_GIT_BIN}" config user.name "libpslog version test"
    WORKING_DIRECTORY "${repo_dir}"
    RESULT_VARIABLE git_name_result
    OUTPUT_QUIET
    ERROR_QUIET
)
if(NOT git_name_result EQUAL 0)
    message(FATAL_ERROR "failed to configure temporary git name")
endif()

execute_process(
    COMMAND "${PSLOG_GIT_BIN}" add README.md
    WORKING_DIRECTORY "${repo_dir}"
    RESULT_VARIABLE git_add_result
    OUTPUT_QUIET
    ERROR_QUIET
)
if(NOT git_add_result EQUAL 0)
    message(FATAL_ERROR "failed to stage temporary repository contents")
endif()

execute_process(
    COMMAND "${PSLOG_GIT_BIN}" commit -m "initial"
    WORKING_DIRECTORY "${repo_dir}"
    RESULT_VARIABLE git_commit_result
    OUTPUT_QUIET
    ERROR_QUIET
)
if(NOT git_commit_result EQUAL 0)
    message(FATAL_ERROR "failed to create initial temporary repository commit")
endif()

execute_process(
    COMMAND "${PSLOG_GIT_BIN}" tag v1.2.3
    WORKING_DIRECTORY "${repo_dir}"
    RESULT_VARIABLE git_tag_result
    OUTPUT_QUIET
    ERROR_QUIET
)
if(NOT git_tag_result EQUAL 0)
    message(FATAL_ERROR "failed to create temporary repository tag")
endif()

execute_process(
    COMMAND "${CMAKE_COMMAND}"
        -DPSLOG_ROOT=${PSLOG_ROOT}
        -DPSLOG_VERSION_SOURCE_DIR=${repo_dir}
        -DPSLOG_VERSION_PROBE_OUTPUT=${tagged_output}
        -P ${PSLOG_ROOT}/tests/version_resolution_probe.cmake
    RESULT_VARIABLE tagged_probe_result
)
if(NOT tagged_probe_result EQUAL 0)
    message(FATAL_ERROR "failed to probe tagged version resolution")
endif()

file(READ "${tagged_output}" tagged_probe_contents)
string(STRIP "${tagged_probe_contents}" tagged_probe_contents)
if(NOT tagged_probe_contents STREQUAL "1.2.3")
    message(FATAL_ERROR
        "expected exact v-tag to resolve to 1.2.3, got '${tagged_probe_contents}'")
endif()

execute_process(
    COMMAND bash "${PSLOG_ROOT}/lua/scripts/release_version.sh"
    WORKING_DIRECTORY "${repo_dir}"
    RESULT_VARIABLE tagged_make_probe_result
    OUTPUT_VARIABLE tagged_make_probe_output
    ERROR_VARIABLE tagged_make_probe_error
)
string(STRIP "${tagged_make_probe_output}" tagged_make_probe_output)
if(NOT tagged_make_probe_result EQUAL 0 OR NOT tagged_make_probe_output STREQUAL "1.2.3")
    message(FATAL_ERROR
        "expected Make version resolver to select lightweight v1.2.3, got '${tagged_make_probe_output}': ${tagged_make_probe_error}")
endif()

set(candidate_output "${test_root}/candidate.txt")
execute_process(
    COMMAND "${CMAKE_COMMAND}"
        -DPSLOG_ROOT=${PSLOG_ROOT}
        -DPSLOG_VERSION_SOURCE_DIR=${repo_dir}
        -DPSLOG_VERSION_OVERRIDE=2.3.4
        -DPSLOG_VERSION_PROBE_OUTPUT=${candidate_output}
        -P ${PSLOG_ROOT}/tests/version_resolution_probe.cmake
    RESULT_VARIABLE candidate_probe_result
    ERROR_VARIABLE candidate_probe_error
)
if(NOT candidate_probe_result EQUAL 0)
    message(FATAL_ERROR "candidate version override failed: ${candidate_probe_error}")
endif()

file(STRINGS "${candidate_output}" candidate_probe_contents)
if(NOT candidate_probe_contents STREQUAL "2.3.4")
    message(FATAL_ERROR "expected the candidate override to resolve to 2.3.4, got '${candidate_probe_contents}'")
endif()

foreach(override IN ITEMS "" "3.4.5")
    set(expected "${override}")
    if(override STREQUAL "")
        set(expected "1.2.3")
    endif()
    execute_process(
        COMMAND "${CMAKE_COMMAND}" -E env "PSLOG_VERSION_OVERRIDE=${override}"
            "${CMAKE_COMMAND}"
            "-DPSLOG_ROOT=${PSLOG_ROOT}"
            "-DPSLOG_VERSION_SOURCE_DIR=${repo_dir}"
            -DPSLOG_VERSION_OVERRIDE=2.3.4
            "-DPSLOG_VERSION_PROBE_OUTPUT=${candidate_output}"
            -P "${PSLOG_ROOT}/tests/version_resolution_probe.cmake"
        COMMAND_ERROR_IS_FATAL ANY
    )
    file(STRINGS "${candidate_output}" candidate_probe_contents)
    if(NOT candidate_probe_contents STREQUAL expected)
        message(FATAL_ERROR "expected the environment selection to resolve to ${expected}, got '${candidate_probe_contents}'")
    endif()
endforeach()

foreach(invalid_override IN ITEMS "1.2.3;invalid" "1.2.3+build.1" "1.2.3-rc.1" "0.01.2")
    execute_process(
        COMMAND "${CMAKE_COMMAND}"
            "-DPSLOG_VERSION_SOURCE_DIR=${repo_dir}"
            "-DPSLOG_VERSION_OVERRIDE=${invalid_override}"
            -P "${PSLOG_ROOT}/cmake/pslog_version.cmake"
        RESULT_VARIABLE malformed_override_result
        ERROR_VARIABLE malformed_override_error
    )
    if(malformed_override_result EQUAL 0 OR NOT malformed_override_error MATCHES "invalid candidate")
        message(FATAL_ERROR "CMake accepted or misreported version '${invalid_override}': ${malformed_override_error}")
    endif()
endforeach()

set(nested_source_dir "${repo_dir}/nested-source-with-version")
set(nested_source_version_output "${test_root}/nested-source-version.txt")
file(MAKE_DIRECTORY "${nested_source_dir}")
file(WRITE "${nested_source_dir}/VERSION" "4.5.6\n")
file(WRITE "${nested_source_dir}/RELEASE_MANIFEST" "VERSION\nRELEASE_MANIFEST\n")
execute_process(
    COMMAND "${CMAKE_COMMAND}"
        -DPSLOG_ROOT=${PSLOG_ROOT}
        -DPSLOG_VERSION_SOURCE_DIR=${nested_source_dir}
        -DPSLOG_VERSION_PROBE_OUTPUT=${nested_source_version_output}
        -P ${PSLOG_ROOT}/tests/version_resolution_probe.cmake
    RESULT_VARIABLE nested_source_version_probe_result
)
if(NOT nested_source_version_probe_result EQUAL 0)
    message(FATAL_ERROR "failed to probe nested non-git VERSION resolution")
endif()

file(READ "${nested_source_version_output}" nested_source_version_probe_contents)
string(STRIP "${nested_source_version_probe_contents}" nested_source_version_probe_contents)
if(NOT nested_source_version_probe_contents STREQUAL "4.5.6")
    message(FATAL_ERROR
        "expected nested non-git VERSION file to resolve to 4.5.6, got '${nested_source_version_probe_contents}'")
endif()

file(APPEND "${repo_dir}/README.md" "next commit\n")
execute_process(
    COMMAND "${PSLOG_GIT_BIN}" add README.md
    WORKING_DIRECTORY "${repo_dir}"
    RESULT_VARIABLE git_add_second_result
    OUTPUT_QUIET
    ERROR_QUIET
)
if(NOT git_add_second_result EQUAL 0)
    message(FATAL_ERROR "failed to stage second temporary repository commit")
endif()

execute_process(
    COMMAND "${PSLOG_GIT_BIN}" commit -m "second"
    WORKING_DIRECTORY "${repo_dir}"
    RESULT_VARIABLE git_second_commit_result
    OUTPUT_QUIET
    ERROR_QUIET
)
if(NOT git_second_commit_result EQUAL 0)
    message(FATAL_ERROR "failed to create second temporary repository commit")
endif()

execute_process(
    COMMAND "${PSLOG_GIT_BIN}" tag -a v2.3.4 -m "annotated version test"
    WORKING_DIRECTORY "${repo_dir}"
    RESULT_VARIABLE annotated_tag_result
    OUTPUT_QUIET
    ERROR_QUIET
)
if(NOT annotated_tag_result EQUAL 0)
    message(FATAL_ERROR "failed to create annotated version test tag")
endif()

execute_process(
    COMMAND "${CMAKE_COMMAND}"
        -DPSLOG_ROOT=${PSLOG_ROOT}
        -DPSLOG_VERSION_SOURCE_DIR=${repo_dir}
        -DPSLOG_VERSION_PROBE_OUTPUT=${test_root}/annotated.txt
        -P ${PSLOG_ROOT}/tests/version_resolution_probe.cmake
    RESULT_VARIABLE annotated_probe_result
    ERROR_VARIABLE annotated_probe_error
)
if(annotated_probe_result EQUAL 0 OR NOT annotated_probe_error MATCHES "lightweight")
    message(FATAL_ERROR "annotated release tags must be rejected: ${annotated_probe_error}")
endif()

execute_process(
    COMMAND bash "${PSLOG_ROOT}/lua/scripts/release_version.sh"
    WORKING_DIRECTORY "${repo_dir}"
    RESULT_VARIABLE annotated_make_probe_result
    ERROR_VARIABLE annotated_make_probe_error
)
if(annotated_make_probe_result EQUAL 0 OR NOT annotated_make_probe_error MATCHES "lightweight")
    message(FATAL_ERROR "Make resolver accepted an annotated release tag: ${annotated_make_probe_error}")
endif()

execute_process(
    COMMAND "${PSLOG_GIT_BIN}" tag -d v2.3.4
    WORKING_DIRECTORY "${repo_dir}"
    RESULT_VARIABLE delete_annotated_tag_result
    OUTPUT_QUIET
    ERROR_QUIET
)
if(NOT delete_annotated_tag_result EQUAL 0)
    message(FATAL_ERROR "failed to remove annotated version test tag")
endif()

execute_process(
    COMMAND "${CMAKE_COMMAND}"
        -DPSLOG_ROOT=${PSLOG_ROOT}
        -DPSLOG_VERSION_SOURCE_DIR=${repo_dir}
        -DPSLOG_VERSION_PROBE_OUTPUT=${untagged_output}
        -P ${PSLOG_ROOT}/tests/version_resolution_probe.cmake
    RESULT_VARIABLE untagged_probe_result
)
if(NOT untagged_probe_result EQUAL 0)
    message(FATAL_ERROR "failed to probe untagged version resolution")
endif()

file(READ "${untagged_output}" untagged_probe_contents)
string(STRIP "${untagged_probe_contents}" untagged_probe_contents)
if(NOT untagged_probe_contents STREQUAL "0.0.0")
    message(FATAL_ERROR
        "expected untagged commit to resolve to 0.0.0, got '${untagged_probe_contents}'")
endif()

set(source_dir "${test_root}/source-with-version")
set(source_version_output "${test_root}/source-version.txt")
file(MAKE_DIRECTORY "${source_dir}")
file(WRITE "${source_dir}/VERSION" "4.5.6\n")
file(WRITE "${source_dir}/RELEASE_MANIFEST" "VERSION\nRELEASE_MANIFEST\n")
execute_process(
    COMMAND "${CMAKE_COMMAND}"
        -DPSLOG_ROOT=${PSLOG_ROOT}
        -DPSLOG_VERSION_SOURCE_DIR=${source_dir}
        -DPSLOG_VERSION_PROBE_OUTPUT=${source_version_output}
        -P ${PSLOG_ROOT}/tests/version_resolution_probe.cmake
    RESULT_VARIABLE source_version_probe_result
)
if(NOT source_version_probe_result EQUAL 0)
    message(FATAL_ERROR "failed to probe non-git VERSION resolution")
endif()

file(READ "${source_version_output}" source_version_probe_contents)
string(STRIP "${source_version_probe_contents}" source_version_probe_contents)
if(NOT source_version_probe_contents STREQUAL "4.5.6")
    message(FATAL_ERROR
        "expected non-git VERSION file to resolve to 4.5.6, got '${source_version_probe_contents}'")
endif()

execute_process(
    COMMAND bash "${PSLOG_ROOT}/lua/scripts/release_version.sh"
    WORKING_DIRECTORY "${source_dir}"
    RESULT_VARIABLE source_make_probe_result
    OUTPUT_VARIABLE source_make_probe_output
    ERROR_VARIABLE source_make_probe_error
)
string(STRIP "${source_make_probe_output}" source_make_probe_output)
if(NOT source_make_probe_result EQUAL 0 OR NOT source_make_probe_output STREQUAL "4.5.6")
    message(FATAL_ERROR
        "expected non-git Make resolver to use VERSION, got '${source_make_probe_output}': ${source_make_probe_error}")
endif()
