if(NOT DEFINED PSLOG_VERSION_SOURCE_DIR OR PSLOG_VERSION_SOURCE_DIR STREQUAL "")
    get_filename_component(PSLOG_VERSION_SOURCE_DIR "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
endif()
set(version_override "${PSLOG_VERSION_OVERRIDE}")
if(DEFINED ENV{PSLOG_VERSION_OVERRIDE})
    set(version_override "$ENV{PSLOG_VERSION_OVERRIDE}")
endif()
execute_process(
    COMMAND "${CMAKE_CURRENT_LIST_DIR}/../lua/scripts/release_version.sh"
        "${PSLOG_VERSION_SOURCE_DIR}" "${version_override}"
    RESULT_VARIABLE version_result OUTPUT_VARIABLE PSLOG_RESOLVED_VERSION
    ERROR_VARIABLE version_error OUTPUT_STRIP_TRAILING_WHITESPACE)
if(NOT version_result EQUAL 0)
    message(FATAL_ERROR "could not resolve libpslog version: ${version_error}")
endif()
set(PSLOG_VERSION_OVERRIDE "${version_override}" CACHE STRING
    "Candidate version override (empty selects the source version)" FORCE)
message(STATUS "libpslog release version: ${PSLOG_RESOLVED_VERSION}")
