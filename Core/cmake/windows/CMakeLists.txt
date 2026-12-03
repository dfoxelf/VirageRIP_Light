# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/../dependencies" "${CMAKE_CURRENT_BINARY_DIR}/dependencies")
find_package(Python3 REQUIRED COMPONENTS Interpreter)
set(ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../..")
set(DATA "${CMAKE_BINARY_DIR}/xml")
file(MAKE_DIRECTORY "${CMAKE_BINARY_DIR}/generated")
# Default source version; Build-Windows.ps1 always forwards its resolved version.
file(STRINGS "${ROOT}/../VERSION" VIRAGERIP_DEFAULT_VERSION LIMIT_COUNT 1)
set(VIRAGERIP_VERSION "${VIRAGERIP_DEFAULT_VERSION}" CACHE STRING "VirageRIP release version")
execute_process(COMMAND "${Python3_EXECUTABLE}" "${ROOT}/packaging/windows/release_version.py"
 --version "${VIRAGERIP_VERSION}" OUTPUT_VARIABLE VIRAGERIP_VERSION_JSON COMMAND_ERROR_IS_FATAL ANY)
configure_file("${ROOT}/cmake/virage_version.h.in"
 "${CMAKE_BINARY_DIR}/generated/virage_version.h" @ONLY)

execute_process(COMMAND "${Python3_EXECUTABLE}" "${ROOT}/tools/curate_xml.py"
 --src "${ROOT}/src/xml" --printers "${ROOT}/data/printers.txt"
 --out "${DATA}" --extra "${ROOT}/src/xml-tirage"
 --manifest "${CMAKE_BINARY_DIR}/xml-manifest.txt" --report "${CMAKE_BINARY_DIR}/xml-report.txt"
 COMMAND_ERROR_IS_FATAL ANY)
execute_process(COMMAND "${Python3_EXECUTABLE}" "${ROOT}/tools/gen_heads.py"
 --xml "${DATA}" --abbrev "${ROOT}/tools/qtr-abbrev.json"
 --c-out "${CMAKE_BINARY_DIR}/generated/heads.c"
 --json-out "${CMAKE_BINARY_DIR}/generated/heads.json" COMMAND_ERROR_IS_FATAL ANY)
add_compile_definitions(HAVE_CONFIG_H=1 _CRT_SECURE_NO_WARNINGS _CRT_NONSTDC_NO_WARNINGS
 _USE_MATH_DEFINES WIN32_LEAN_AND_MEAN NOMINMAX TIRAGE_PPD_VERSION="0.1.0")
add_compile_options(/W3 /we4013 /utf-8 /FI"${ROOT}/src/windows/compat/windows_compat.h")
include_directories(BEFORE "${ROOT}/src/windows/compat" "${ROOT}/include" "${ROOT}/src/main" "${ROOT}/config" "${ROOT}/src/windows" "${ROOT}/src/image")
add_library(wincompat STATIC "${ROOT}/src/windows/compat/windows_compat.c" "${ROOT}/src/windows/compat/getopt.c")
add_library(tiragecore STATIC
 "${ROOT}/src/main/array.c"
 "${ROOT}/src/main/bit-ops.c"
 "${ROOT}/src/main/buffer-image.c"
 "${ROOT}/src/main/channel.c"
 "${ROOT}/src/main/color-conversions.c"
 "${ROOT}/src/main/color.c"
 "${ROOT}/src/main/curve-cache.c"
 "${ROOT}/src/main/curve.c"
 "${ROOT}/src/main/dither-ed.c"
 "${ROOT}/src/main/dither-eventone.c"
 "${ROOT}/src/main/dither-inks.c"
 "${ROOT}/src/main/dither-main.c"
 "${ROOT}/src/main/dither-ordered.c"
 "${ROOT}/src/main/dither-predithered.c"
 "${ROOT}/src/main/dither-very-fast.c"
 "${ROOT}/src/main/escp2-channels.c"
 "${ROOT}/src/main/escp2-driver.c"
 "${ROOT}/src/main/escp2-papers.c"
 "${ROOT}/src/main/escp2-resolutions.c"
 "${ROOT}/src/main/generic-options.c"
 "${ROOT}/src/main/image.c"
 "${ROOT}/src/main/module.c"
 "${ROOT}/src/main/mxml-attr.c"
 "${ROOT}/src/main/mxml-file.c"
 "${ROOT}/src/main/mxml-node.c"
 "${ROOT}/src/main/mxml-search.c"
 "${ROOT}/src/main/path.c"
 "${ROOT}/src/main/print-color.c"
 "${ROOT}/src/main/print-dither-matrices.c"
 "${ROOT}/src/main/print-escp2-data.c"
 "${ROOT}/src/main/print-escp2.c"
 "${ROOT}/src/main/print-list.c"
 "${ROOT}/src/main/print-papers.c"
 "${ROOT}/src/main/print-util.c"
 "${ROOT}/src/main/print-vars.c"
 "${ROOT}/src/main/print-version.c"
 "${ROOT}/src/main/print-weave.c"
 "${ROOT}/src/main/printers.c"
 "${ROOT}/src/main/refcache.c"
 "${ROOT}/src/main/sequence.c"
 "${ROOT}/src/main/string-list.c"
 "${ROOT}/src/main/xml.c"
)
target_link_libraries(tiragecore PUBLIC wincompat)
add_library(tirage STATIC
 "${ROOT}/src/tirage/tirage.c"
 "${ROOT}/src/tirage/tirage-job.c"
 "${ROOT}/src/tirage/tirage-heads-util.c"
 "${ROOT}/src/tirage/tirage-curveset.c"
 "${ROOT}/src/tirage/tirage-lut.c"
 "${ROOT}/src/tirage/tirage-quad.c"
 "${ROOT}/src/tirage/tirage-json.c"
 "${ROOT}/src/tirage/tirage-tcp.c"
 "${ROOT}/src/tirage/tirage-ppd.c"
 "${ROOT}/src/tirage/tirage-resample.c"
 "${CMAKE_BINARY_DIR}/generated/heads.c")
target_link_libraries(tirage PUBLIC tiragecore)
foreach(pair "tirage-print|src/windows/tirage-print.c" "tirage-curves|src/tools/virage-curves.c" "tirage-genppd|src/tools/virage-genppd.c")
 string(REPLACE "|" ";" fields "${pair}")
 list(GET fields 0 name)
 list(GET fields 1 source)
 add_executable(${name} "${ROOT}/${source}" "${ROOT}/src/windows/compat/windows_entry.c")
 set_source_files_properties("${ROOT}/${source}" PROPERTIES COMPILE_DEFINITIONS "main=tirage_main")
 target_link_libraries(${name} PRIVATE tirage)
endforeach()
enable_testing()
foreach(name heads curveset lut quad resample calimage tcp ppd-profiles)
 add_executable(test-${name} "${ROOT}/test/tests/test-${name}.c")
 target_link_libraries(test-${name} PRIVATE tirage)
 if(name STREQUAL "tcp" OR name STREQUAL "ppd-profiles")
  add_test(NAME ${name} COMMAND test-${name} "${ROOT}/test/fixtures")
 else()
  add_test(NAME ${name} COMMAND test-${name})
 endif()
 set_tests_properties(${name} PROPERTIES ENVIRONMENT "STP_DATA_PATH=${DATA}")
endforeach()
foreach(pair "printers|src/testpattern/printers.c" "printer_options|src/testpattern/printer_options.c" "curve|test/curve.c" "unprint|test/unprint.c" "check_duplicate_printers|test/check_duplicate_printers.c")
 string(REPLACE "|" ";" fields "${pair}")
 list(GET fields 0 name)
 list(GET fields 1 source)
 add_executable(${name} "${ROOT}/${source}")
 target_link_libraries(${name} PRIVATE tiragecore)
endforeach()
add_test(NAME curve COMMAND curve)
add_test(NAME printers COMMAND printers)
add_test(NAME duplicate_printers COMMAND check_duplicate_printers)
set_tests_properties(curve printers duplicate_printers PROPERTIES ENVIRONMENT "STP_DATA_PATH=${DATA}")
install(TARGETS tirage-print tirage-curves tirage-genppd printers printer_options unprint RUNTIME DESTINATION .)
install(DIRECTORY "${DATA}/" DESTINATION xml)
install(FILES "${CMAKE_BINARY_DIR}/generated/heads.json" "${ROOT}/../LICENSE" "${ROOT}/AUTHORS" DESTINATION .)

add_executable(tirage-submit "${ROOT}/src/windows/tirage-submit.c" "${ROOT}/src/windows/stream_output.c" "${ROOT}/src/windows/usb_devices.c")
target_link_libraries(tirage-submit PRIVATE wincompat winspool ws2_32)
install(TARGETS tirage-submit RUNTIME DESTINATION .)

file(MAKE_DIRECTORY "${CMAKE_BINARY_DIR}/test-tmp")
set_tests_properties(ppd-profiles PROPERTIES ENVIRONMENT "STP_DATA_PATH=${DATA};TMPDIR=${CMAKE_BINARY_DIR}/test-tmp")
set_tests_properties(curveset PROPERTIES ENVIRONMENT "STP_DATA_PATH=${DATA};TMPDIR=${CMAKE_BINARY_DIR}/test-tmp")
add_test(NAME curated_manifest COMMAND "${CMAKE_COMMAND}" -E compare_files "${ROOT}/data/xml-manifest.txt" "${CMAKE_BINARY_DIR}/xml-manifest.txt")

target_sources(tirage-print PRIVATE "${ROOT}/src/windows/stream_output.c" "${ROOT}/src/windows/usb_devices.c" "${ROOT}/src/image/tiff_input.c" "${ROOT}/src/image/page_layout.c" "${ROOT}/src/windows/cli_aliases.c")
target_link_libraries(tirage-print PRIVATE TIFF::tiff)
target_link_libraries(tirage-print PRIVATE winspool ws2_32)

add_executable(testpattern "${ROOT}/src/testpattern/testpattern.c" "${ROOT}/src/testpattern/testpatterny.c" "${ROOT}/src/testpattern/testpatternl.c" "${ROOT}/src/testpattern/testpattern-target.c" "${ROOT}/src/testpattern/testpattern-font.c" "${ROOT}/src/windows/compat/windows_entry.c")
set_source_files_properties("${ROOT}/src/testpattern/testpattern.c" PROPERTIES COMPILE_DEFINITIONS main=tirage_main)
target_include_directories(testpattern PRIVATE "${ROOT}/src/testpattern")
target_link_libraries(testpattern PRIVATE tiragecore TIFF::tiff)

target_link_libraries(tirage-print PRIVATE setupapi)
target_link_libraries(tirage-submit PRIVATE setupapi)

add_executable(test-tiff-reader "${ROOT}/tests/windows/test_tiff_reader.c" "${ROOT}/src/image/tiff_input.c" "${ROOT}/src/windows/compat/windows_entry.c")
set_source_files_properties("${ROOT}/tests/windows/test_tiff_reader.c" PROPERTIES COMPILE_DEFINITIONS main=tirage_main)
target_link_libraries(test-tiff-reader PRIVATE wincompat TIFF::tiff)

# Include the Windows-port GPLv3 grant alongside unchanged upstream licenses.
install(FILES "${ROOT}/../LICENSES/GPL-3.0-only.txt" DESTINATION licenses)
install(FILES "${ROOT}/../LICENSE_WINDOWS.txt" DESTINATION .)

add_executable(test-page-layout "${ROOT}/tests/windows/test_page_layout.c" "${ROOT}/src/image/page_layout.c")
target_link_libraries(test-page-layout PRIVATE tirage)
add_test(NAME page_layout COMMAND test-page-layout)

# Public executable names. Internal upstream API names preserve source compatibility.
set_target_properties(tirage-print PROPERTIES OUTPUT_NAME virage-print)
set_target_properties(tirage-submit PROPERTIES OUTPUT_NAME virage-submit)
set_target_properties(tirage-curves PROPERTIES OUTPUT_NAME virage-curves)
set_target_properties(tirage-genppd PROPERTIES OUTPUT_NAME virage-genppd)
set_target_properties(printers PROPERTIES OUTPUT_NAME virage-models)
set_target_properties(printer_options PROPERTIES OUTPUT_NAME virage-options)
set_target_properties(unprint PROPERTIES OUTPUT_NAME virage-unprint)

target_sources(tirage-print PRIVATE "${ROOT}/src/image/profile_blend.c")

add_executable(test-profile-blend "${ROOT}/tests/windows/test_profile_blend.c" "${ROOT}/src/image/profile_blend.c")
target_link_libraries(test-profile-blend PRIVATE tirage)
add_test(NAME profile-blend COMMAND test-profile-blend)


install(FILES "${ROOT}/../LICENSES/GPL-2.0-or-later.txt" DESTINATION licenses)

add_executable(test-raster-precision "${ROOT}/tests/windows/test_raster_precision.c")
add_test(NAME raster-precision COMMAND test-raster-precision)

add_executable(test-thumbnail-preview "${ROOT}/tests/windows/test_thumbnail_preview.c")
target_link_libraries(test-thumbnail-preview PRIVATE tirage)
add_test(NAME thumbnail-preview COMMAND test-thumbnail-preview)

add_executable(test-mode-density "${ROOT}/tests/windows/test_mode_density.c")
target_include_directories(test-mode-density PRIVATE "${ROOT}/src/tirage")
add_test(NAME mode-density COMMAND test-mode-density)

add_executable(test-job-cancel "${ROOT}/tests/windows/test_job_cancel.c")
target_link_libraries(test-job-cancel PRIVATE tirage)
add_test(NAME job-cancel COMMAND test-job-cancel)
set_tests_properties(job-cancel PROPERTIES ENVIRONMENT "STP_DATA_PATH=${DATA}")

# Portable testpattern generation and bounded, read-only USB status.
# Build the original escputil with its standard executable name.
add_executable(escputil "${ROOT}/src/escputil/escputil.c"
 "${ROOT}/src/escputil/escputil-queue.c"
 "${ROOT}/src/escputil/escputil-win32.c" "${ROOT}/src/windows/usb_devices.c" "${ROOT}/src/windows/stream_output.c" "${ROOT}/src/windows/compat/windows_entry.c")
set_source_files_properties("${ROOT}/src/escputil/escputil.c" PROPERTIES COMPILE_DEFINITIONS main=tirage_main)
target_include_directories(escputil BEFORE PRIVATE
 "${ROOT}/src/windows/compat" "${ROOT}/src/windows")
add_library(escputil-protocol STATIC
 "${ROOT}/src/escputil/d4lib.c" "${ROOT}/src/escputil/escputil-status.c"
 "${ROOT}/src/escputil/escputil-snmp.c" "${ROOT}/src/escputil/escputil-remote.c")
target_include_directories(escputil-protocol PUBLIC "${ROOT}/src/escputil")
target_link_libraries(escputil PRIVATE escputil-protocol tiragecore setupapi ws2_32 winspool ole32 uuid advapi32)

add_executable(test-escputil-queue "${ROOT}/tests/windows/test_escputil_queue.c"
 "${ROOT}/src/escputil/escputil-queue.c" "${ROOT}/src/escputil/escputil-status.c")
target_include_directories(test-escputil-queue PRIVATE "${ROOT}/src/escputil")
target_link_libraries(test-escputil-queue PRIVATE ole32 uuid winspool advapi32)
add_test(NAME escputil-queue COMMAND test-escputil-queue)
install(TARGETS testpattern escputil RUNTIME DESTINATION .)

add_executable(test-device-io "${ROOT}/tests/windows/test-device-io.c" "${ROOT}/src/windows/usb_devices.c" "${ROOT}/src/windows/stream_output.c")
target_include_directories(test-device-io PRIVATE "${ROOT}/src/windows")
target_link_libraries(test-device-io PRIVATE escputil-protocol wincompat setupapi ws2_32 winspool)
add_test(NAME device-io COMMAND test-device-io)

target_include_directories(tirage-print PRIVATE "${CMAKE_BINARY_DIR}/generated")
# MSBuild excludes headers below TEMP from dependency tracking. Changing the
# compiler command also invalidates existing objects when the release changes.
target_compile_definitions(tirage-print PRIVATE VIRAGERIP_VERSION="${VIRAGERIP_VERSION}")
add_test(NAME release-version COMMAND "${Python3_EXECUTABLE}" "${ROOT}/tests/windows/test_release_version.py")

add_executable(test-escputil-d4 "${ROOT}/tests/windows/test_escputil_d4.c")
target_include_directories(test-escputil-d4 PRIVATE "${ROOT}/src/escputil")
add_test(NAME escputil-d4 COMMAND test-escputil-d4)

add_test(NAME escputil-cli COMMAND "${Python3_EXECUTABLE}"
 "${ROOT}/tests/windows/escputil_check.py"
 --runtime "$<TARGET_FILE_DIR:escputil>" --data "${DATA}")

add_test(NAME escputil-snmp COMMAND "${Python3_EXECUTABLE}"
 "${ROOT}/tests/windows/escputil_snmp_check.py"
 --runtime "$<TARGET_FILE_DIR:escputil>" --data "${DATA}")
set_tests_properties(escputil-snmp PROPERTIES SKIP_RETURN_CODE 77)

add_test(NAME testpattern-scenarios COMMAND "${Python3_EXECUTABLE}"
 -X utf8 "${ROOT}/tests/windows/testpattern_check.py" --build "${CMAKE_BINARY_DIR}")

install(FILES "${ROOT}/docs/TESTPATTERN_RU.txt" DESTINATION .)
install(DIRECTORY "${ROOT}/src/testpattern/samples/" DESTINATION patterns FILES_MATCHING PATTERN "*.tp")

# Native GUI launcher: no console allocation and no additional runtime libraries.
enable_language(RC)
string(JSON VIRAGERIP_NUMERIC_VERSION GET "${VIRAGERIP_VERSION_JSON}" numeric_version)
string(REPLACE "." "," VIRAGERIP_FILE_VERSION "${VIRAGERIP_NUMERIC_VERSION}")
set(VIRAGE_GUI_ICON "${ROOT}/../Installer/VirageRIP-v2.ico")
configure_file("${ROOT}/src/windows/virage-gui.rc.in" "${CMAKE_BINARY_DIR}/generated/virage-gui.rc" @ONLY)
add_executable(virage-gui WIN32 "${ROOT}/src/windows/virage-gui.c" "${CMAKE_BINARY_DIR}/generated/virage-gui.rc")
set_target_properties(virage-gui PROPERTIES OUTPUT_NAME VirageRIP)
target_link_libraries(virage-gui PRIVATE user32)
install(TARGETS virage-gui RUNTIME DESTINATION .)
add_test(NAME gui-launcher COMMAND "${Python3_EXECUTABLE}" -X utf8
 "${ROOT}/tests/windows/launcher_check.py" --exe "$<TARGET_FILE:virage-gui>")

add_test(NAME ppd-compat COMMAND "${Python3_EXECUTABLE}" -X utf8
 "${ROOT}/tests/windows/ppd_compat_check.py"
 --runtime "$<TARGET_FILE_DIR:tirage-genppd>" --data "${DATA}")

# TIFF/crop verification uses the same optional test dependencies as -VerifyTiff.
add_test(NAME image-crop COMMAND "${Python3_EXECUTABLE}" -X utf8
 "${ROOT}/tests/windows/crop_check.py" --runtime "$<TARGET_FILE_DIR:tirage-print>" --data "${DATA}")
set_tests_properties(image-crop PROPERTIES SKIP_RETURN_CODE 77)

add_executable(test-dither-domain "${ROOT}/tests/windows/test_dither_domain.c")
target_link_libraries(test-dither-domain PRIVATE tirage)
add_test(NAME dither-input-domain COMMAND test-dither-domain)
set_tests_properties(dither-input-domain PROPERTIES ENVIRONMENT "STP_DATA_PATH=${DATA}")
