if(NOT DEFINED PSLOG_VERSION_SOURCE_DIR OR PSLOG_VERSION_SOURCE_DIR STREQUAL "")
    get_filename_component(PSLOG_VERSION_SOURCE_DIR "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
endif()
if(DEFINED PSLOG_VERSION_OVERRIDE AND NOT PSLOG_VERSION_OVERRIDE STREQUAL "")
    set(version_override_argument "${PSLOG_VERSION_OVERRIDE}")
endif()
execute_process(
    COMMAND "${CMAKE_CURRENT_LIST_DIR}/../lua/scripts/release_version.sh"
        "${PSLOG_VERSION_SOURCE_DIR}" ${version_override_argument}
    RESULT_VARIABLE version_result OUTPUT_VARIABLE PSLOG_RESOLVED_VERSION
    ERROR_VARIABLE version_error OUTPUT_STRIP_TRAILING_WHITESPACE)
if(NOT version_result EQUAL 0 OR
   NOT PSLOG_RESOLVED_VERSION MATCHES "^([0-9]+)\\.([0-9]+)\\.([0-9]+)([-+].*)?$")
    message(FATAL_ERROR "could not resolve libpslog version: ${version_error}")
endif()
set(PSLOG_VERSION_MAJOR "${CMAKE_MATCH_1}")
set(PSLOG_VERSION_MINOR "${CMAKE_MATCH_2}")
set(PSLOG_VERSION_PATCH "${CMAKE_MATCH_3}")
set(PSLOG_PROJECT_VERSION_CORE "${PSLOG_VERSION_MAJOR}.${PSLOG_VERSION_MINOR}.${PSLOG_VERSION_PATCH}")
message(STATUS "libpslog release version: ${PSLOG_RESOLVED_VERSION}")
