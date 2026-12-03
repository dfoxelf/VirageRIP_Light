# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
# Windows port contributions; original authorship and license notices follow.

cmake_minimum_required(VERSION 3.24)
if(WIN32)
  project(VirageRIP VERSION 0.1.0 LANGUAGES C)
  enable_testing()
  add_subdirectory(cmake/windows windows)
  return()
endif()
cmake_minimum_required(VERSION 3.24)

# Universal macOS build, deployment target 13. Set before project().
set(CMAKE_OSX_ARCHITECTURES "arm64;x86_64" CACHE STRING "Target architectures")
set(CMAKE_OSX_DEPLOYMENT_TARGET "13.0" CACHE STRING "Minimum macOS version")

project(TirageCore
  VERSION 0.2.1
  DESCRIPTION "TirageRIP print engine: Epson-only Gutenprint 5.3.5 fork"
  LANGUAGES C)

set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS ON)          # gnu99: keeps BSD symbols visible on Darwin
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE RelWithDebInfo CACHE STRING "Build type" FORCE)
endif()

# Where the engine finds its XML data at run time. Development builds use the
# curated tree generated below; the installed bundle path is baked in for
# install builds.
set(TIRAGE_XML_DIR "${CMAKE_BINARY_DIR}/xml" CACHE PATH
    "Directory containing printers/, escp2/, papers/, dither/")

# --------------------------------------------------------------------------
# Curated XML data: only the printers in data/printers.txt and the files
# they reference (tools/Curate-Xml.ps1). The committed manifest is the review
# artifact; the curated_manifest test fails when it drifts.
# --------------------------------------------------------------------------
file(GLOB_RECURSE TIRAGE_XML_SOURCES CONFIGURE_DEPENDS
     ${CMAKE_CURRENT_SOURCE_DIR}/src/xml/*.xml ${CMAKE_CURRENT_SOURCE_DIR}/src/xml-tirage/*.xml)
set(TIRAGE_XML_STAMP ${CMAKE_BINARY_DIR}/xml.stamp)
find_program(TIRAGE_POWERSHELL NAMES pwsh REQUIRED)
add_custom_command(
  OUTPUT ${TIRAGE_XML_STAMP} ${CMAKE_BINARY_DIR}/xml-manifest.txt ${CMAKE_BINARY_DIR}/xml-report.txt
  COMMAND "${TIRAGE_POWERSHELL}" -NoProfile -File ${CMAKE_CURRENT_SOURCE_DIR}/tools/Curate-Xml.ps1
          -Source ${CMAKE_CURRENT_SOURCE_DIR}/src/xml
          -Printers ${CMAKE_CURRENT_SOURCE_DIR}/data/printers.txt
          -Output ${CMAKE_BINARY_DIR}/xml
          -Overlay ${CMAKE_CURRENT_SOURCE_DIR}/src/xml-tirage
          -Manifest ${CMAKE_BINARY_DIR}/xml-manifest.txt
          -Report ${CMAKE_BINARY_DIR}/xml-report.txt
  COMMAND ${CMAKE_COMMAND} -E touch ${TIRAGE_XML_STAMP}
  DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/tools/Curate-Xml.ps1
          ${CMAKE_CURRENT_SOURCE_DIR}/data/printers.txt
          ${TIRAGE_XML_SOURCES}
  COMMENT "Curating Gutenprint XML data for the printers in data/printers.txt"
  VERBATIM)
add_custom_target(curated_xml ALL DEPENDS ${TIRAGE_XML_STAMP})
add_custom_target(update_manifest
  COMMAND ${CMAKE_COMMAND} -E copy ${CMAKE_BINARY_DIR}/xml-manifest.txt
          ${CMAKE_CURRENT_SOURCE_DIR}/data/xml-manifest.txt
  COMMENT "Copying the curated XML manifest into data/ (commit it)")
add_dependencies(update_manifest curated_xml)

add_compile_definitions(HAVE_CONFIG_H=1)
add_compile_options(-Wall -Wextra -Wno-unused-parameter -Wno-sign-compare
                    -Wmissing-prototypes -Wwrite-strings -Wformat
                    -Wno-missing-field-initializers)

find_library(CUPS_LIBRARY cups REQUIRED)
find_library(CUPSIMAGE_LIBRARY cupsimage)
find_package(ZLIB REQUIRED)
find_package(TIFF REQUIRED)

# --------------------------------------------------------------------------
# libtiragecore: Gutenprint core + escp2 driver + traditional color module
# --------------------------------------------------------------------------
set(CORE_SOURCES
  src/main/array.c src/main/bit-ops.c src/main/buffer-image.c src/main/channel.c
  src/main/color-conversions.c src/main/color.c src/main/curve-cache.c src/main/curve.c
  src/main/dither-ed.c src/main/dither-eventone.c src/main/dither-inks.c
  src/main/dither-main.c src/main/dither-ordered.c src/main/dither-predithered.c
  src/main/dither-very-fast.c src/main/escp2-channels.c src/main/escp2-driver.c
  src/main/escp2-papers.c src/main/escp2-resolutions.c src/main/generic-options.c
  src/main/image.c src/main/module.c src/main/mxml-attr.c src/main/mxml-file.c
  src/main/mxml-node.c src/main/mxml-search.c src/main/path.c src/main/print-color.c
  src/main/print-dither-matrices.c src/main/print-escp2-data.c src/main/print-escp2.c
  src/main/print-list.c src/main/print-papers.c src/main/print-util.c src/main/print-vars.c
  src/main/print-version.c src/main/print-weave.c src/main/printers.c src/main/refcache.c
  src/main/sequence.c src/main/string-list.c src/main/xml.c)

add_library(tiragecore STATIC ${CORE_SOURCES})
target_include_directories(tiragecore
  PUBLIC  ${CMAKE_CURRENT_SOURCE_DIR}/include ${CMAKE_CURRENT_SOURCE_DIR}/config
  PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src/main)
target_compile_definitions(tiragecore PRIVATE PKGXMLDATADIR="${TIRAGE_XML_DIR}")
target_link_libraries(tiragecore PUBLIC m)

# --------------------------------------------------------------------------
# libtirage: TirageRIP driver layer (head registry, curve sets, LUTs, jobs)
# --------------------------------------------------------------------------
set(TIRAGE_HEADS_C ${CMAKE_BINARY_DIR}/generated/tirage-heads.c)
set(TIRAGE_HEADS_JSON ${CMAKE_BINARY_DIR}/generated/tirage-heads.json)
add_custom_command(
  OUTPUT ${TIRAGE_HEADS_C} ${TIRAGE_HEADS_JSON}
  COMMAND ${CMAKE_COMMAND} -E make_directory ${CMAKE_BINARY_DIR}/generated
  COMMAND "${TIRAGE_POWERSHELL}" -NoProfile -File ${CMAKE_CURRENT_SOURCE_DIR}/tools/New-HeadTable.ps1
          -Xml ${CMAKE_BINARY_DIR}/xml
          -Abbreviations ${CMAKE_CURRENT_SOURCE_DIR}/tools/qtr-abbrev.json
          -COutput ${TIRAGE_HEADS_C} -JsonOutput ${TIRAGE_HEADS_JSON}
  # File-level dependencies re-run the generator whenever the curated XML
  # would change; ordering after XML curation comes from the target
  # dependency below. (Listing xml.stamp here would attach the curate command
  # to this target too, which Xcode's build system rejects.)
  DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/tools/New-HeadTable.ps1
          ${CMAKE_CURRENT_SOURCE_DIR}/tools/qtr-abbrev.json
          ${CMAKE_CURRENT_SOURCE_DIR}/data/printers.txt
          ${TIRAGE_XML_SOURCES}
  COMMENT "Generating the head-slot registry from the curated XML"
  VERBATIM)
set(TIRAGE_SOURCES
  src/tirage/tirage.c
  src/tirage/tirage-job.c
  src/tirage/tirage-heads-util.c
  src/tirage/tirage-curveset.c
  src/tirage/tirage-lut.c
  src/tirage/tirage-quad.c
  src/tirage/tirage-json.c
  src/tirage/tirage-tcp.c
  src/tirage/tirage-ppd.c
  src/tirage/tirage-resample.c
  ${TIRAGE_HEADS_C})
add_library(tirage STATIC ${TIRAGE_SOURCES})
target_compile_definitions(tirage PRIVATE TIRAGE_PPD_VERSION="${PROJECT_VERSION}")
add_dependencies(tirage curated_xml)   # the head registry reads build/xml
target_include_directories(tirage PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/include)
target_link_libraries(tirage PUBLIC tiragecore)

# --------------------------------------------------------------------------
# CUPS side: raster filter, PPD generator, dynamic PPD driver, command filter
# --------------------------------------------------------------------------
add_library(cups_i18n OBJECT src/cups/i18n.c)
target_include_directories(cups_i18n PRIVATE include config)

add_executable(rastertogutenprint src/cups/rastertogutenprint.c $<TARGET_OBJECTS:cups_i18n>)
add_executable(cups-genppd src/cups/cups-genppd.c src/cups/genppd.c $<TARGET_OBJECTS:cups_i18n>)
add_executable(gutenprint-ppd-driver src/cups/gutenprint.c src/cups/genppd.c $<TARGET_OBJECTS:cups_i18n>)
add_executable(commandtoepson src/cups/commandtoepson.c)
foreach(t rastertogutenprint cups-genppd gutenprint-ppd-driver commandtoepson)
  target_link_libraries(${t} PRIVATE tiragecore ${CUPS_LIBRARY} ZLIB::ZLIB)
  if(CUPSIMAGE_LIBRARY)
    target_link_libraries(${t} PRIVATE ${CUPSIMAGE_LIBRARY})
  endif()
  target_compile_options(${t} PRIVATE -Wno-deprecated-declarations)
endforeach()

# --------------------------------------------------------------------------
# Test / development tools
# --------------------------------------------------------------------------
add_executable(testpattern src/testpattern/testpattern.c src/testpattern/testpatterny.c
                           src/testpattern/testpatternl.c src/testpattern/testpattern-target.c src/testpattern/testpattern-font.c)
target_include_directories(testpattern PRIVATE src/testpattern)
target_link_libraries(testpattern PRIVATE TIFF::TIFF)
target_compile_options(testpattern PRIVATE -Wno-unused-function -Wno-missing-prototypes)
add_executable(printers src/testpattern/printers.c)
add_executable(printer_options src/testpattern/printer_options.c)
add_executable(unprint test/unprint.c)
add_executable(escp2-weavetest test/escp2-weavetest.c)
target_include_directories(escp2-weavetest PRIVATE src/main)
add_executable(curve test/curve.c)
add_executable(xml-curve test/xml-curve.c)
add_executable(testdither test/testdither.c)
target_include_directories(testdither PRIVATE src/main)
add_executable(check_duplicate_printers test/check_duplicate_printers.c)
add_executable(escputil src/escputil/escputil.c src/escputil/d4lib.c
  src/escputil/escputil-status.c src/escputil/escputil-remote.c)
foreach(t testpattern printers printer_options unprint escp2-weavetest curve xml-curve
          testdither check_duplicate_printers escputil)
  target_link_libraries(${t} PRIVATE tiragecore)
endforeach()

# The legacy whole-image CLI was removed; the Windows streaming CLI is
# built independently in cmake/windows/CMakeLists.txt. CUPS rastertotirage is retained.
add_executable(tirage-genppd src/cups/tirage-genppd.c)
target_link_libraries(tirage-genppd PRIVATE tirage)
add_executable(tirage-queue src/cups/tirage-queue.c)
target_link_libraries(tirage-queue PRIVATE tirage)
add_executable(rastertotirage src/cups/rastertotirage.c)
target_link_libraries(rastertotirage PRIVATE tirage ${CUPS_LIBRARY})
add_executable(mkraster src/tools/mkraster.c)
target_link_libraries(mkraster PRIVATE ${CUPS_LIBRARY})
foreach(t rastertotirage mkraster)
  if(CUPSIMAGE_LIBRARY)
    target_link_libraries(${t} PRIVATE ${CUPSIMAGE_LIBRARY})
  endif()
  target_compile_options(${t} PRIVATE -Wno-deprecated-declarations)
endforeach()
add_executable(tirage-curves src/tools/tirage-curves.c)
target_link_libraries(tirage-curves PRIVATE tirage)

foreach(t test-heads test-curveset test-lut test-quad test-resample test-calimage test-tcp test-ppd-profiles)
  add_executable(${t} test/tests/${t}.c)
  target_link_libraries(${t} PRIVATE tirage)
endforeach()

# --------------------------------------------------------------------------
# Tests (no printer needed)
# --------------------------------------------------------------------------
enable_testing()
add_test(NAME head_registry COMMAND test-heads)
add_test(NAME curveset_loader COMMAND test-curveset)
add_test(NAME lut_math COMMAND test-lut)
add_test(NAME quad_import COMMAND test-quad)
add_test(NAME resample_65 COMMAND test-resample)
add_test(NAME calibration_image COMMAND test-calimage)
add_test(NAME tcp_profiles COMMAND test-tcp ${CMAKE_CURRENT_SOURCE_DIR}/test/fixtures)
add_test(NAME ppd_profiles COMMAND test-ppd-profiles ${CMAKE_CURRENT_SOURCE_DIR}/test/fixtures)
set_tests_properties(head_registry PROPERTIES ENVIRONMENT "STP_DATA_PATH=${TIRAGE_XML_DIR}")
add_test(NAME duplicate_printers COMMAND check_duplicate_printers)
add_test(NAME curve_selftest COMMAND curve)
add_test(NAME list_printers COMMAND printers)
add_test(NAME curated_manifest
  COMMAND ${CMAKE_COMMAND} -E compare_files
          ${CMAKE_CURRENT_SOURCE_DIR}/data/xml-manifest.txt ${CMAKE_BINARY_DIR}/xml-manifest.txt)
find_program(XMLLINT xmllint)
if(XMLLINT)
  add_test(NAME xml_wellformed
    COMMAND sh -c "find '${TIRAGE_XML_DIR}' -name '*.xml' -print0 | xargs -0 '${XMLLINT}' --noout")
endif()
add_test(NAME ppd_lint
  COMMAND sh ${CMAKE_CURRENT_SOURCE_DIR}/test/ppd-lint.sh $<TARGET_FILE:tirage-genppd> ${CMAKE_CURRENT_SOURCE_DIR}/data/printers.txt)
add_test(NAME ppd_paper_sizes
  COMMAND sh ${CMAKE_CURRENT_SOURCE_DIR}/test/ppd-sizes.sh $<TARGET_FILE:tirage-genppd> $<TARGET_FILE:rastertotirage>
          $<TARGET_FILE:mkraster> ${CMAKE_CURRENT_SOURCE_DIR}/data/printers.txt)
add_test(NAME curves_lint
  COMMAND sh ${CMAKE_CURRENT_SOURCE_DIR}/test/curves-lint.sh $<TARGET_FILE:tirage-curves> ${CMAKE_CURRENT_SOURCE_DIR}/test/fixtures)
add_test(NAME golden_escp2
  COMMAND sh ${CMAKE_CURRENT_SOURCE_DIR}/test/golden/run-golden.sh
          $<TARGET_FILE_DIR:testpattern> ${TIRAGE_XML_DIR})
set_tests_properties(duplicate_printers curve_selftest list_printers golden_escp2 ppd_lint ppd_paper_sizes ppd_profiles curves_lint
  PROPERTIES ENVIRONMENT "STP_DATA_PATH=${TIRAGE_XML_DIR}")

# --------------------------------------------------------------------------
# Install: assemble TirageRIP.bundle. Deployment prefix: /Library/Printers/TirageRIP
# (Curves/ and Logs/ live beside the bundle and are created by the installer.)
# --------------------------------------------------------------------------
set(TIRAGE_VERSION ${PROJECT_VERSION})
configure_file(packaging/Info.plist.in ${CMAKE_BINARY_DIR}/Info.plist @ONLY)
set(TIRAGE_BUNDLE TirageRIP.bundle/Contents)
install(TARGETS rastertotirage commandtoepson tirage-genppd tirage-queue
                tirage-curves mkraster unprint escputil testpattern
        RUNTIME DESTINATION ${TIRAGE_BUNDLE}/MacOS)
install(DIRECTORY ${CMAKE_BINARY_DIR}/xml/ DESTINATION ${TIRAGE_BUNDLE}/Resources/xml)
install(FILES ${TIRAGE_HEADS_JSON} data/TirageRIP.icns DESTINATION ${TIRAGE_BUNDLE}/Resources)
install(FILES ${CMAKE_BINARY_DIR}/Info.plist DESTINATION ${TIRAGE_BUNDLE})
install(FILES ${CMAKE_CURRENT_SOURCE_DIR}/src/cups/command.types DESTINATION ${TIRAGE_BUNDLE}/Resources)
install(FILES ${CMAKE_CURRENT_SOURCE_DIR}/data/printers.txt DESTINATION ${TIRAGE_BUNDLE}/Resources)

# --------------------------------------------------------------------------
# Print dialog extension: the "TirageRIP" pane of the system print dialog
# (src/pde). Installed beside the bundle as plugin/TirageRIPPDE.plugin and
# named by every TirageRIP PPD's *APDialogExtension.
# --------------------------------------------------------------------------
enable_language(OBJC)
configure_file(packaging/PDE-Info.plist.in ${CMAKE_BINARY_DIR}/PDE-Info.plist @ONLY)
add_library(tirage_pde MODULE src/pde/TirageRIPPDE.m)
set_target_properties(tirage_pde PROPERTIES BUNDLE TRUE BUNDLE_EXTENSION plugin OUTPUT_NAME TirageRIPPDE
  MACOSX_BUNDLE_INFO_PLIST ${CMAKE_BINARY_DIR}/PDE-Info.plist)
target_compile_options(tirage_pde PRIVATE -fobjc-arc -Wno-deprecated-declarations)
target_link_libraries(tirage_pde PRIVATE "-framework Cocoa" "-framework ApplicationServices" ${CUPS_LIBRARY})
# A signature on the build tree's bundle seals its Info.plist, which a
# version change rewrites without relinking; the print system (and
# pde_panel) then refuses a bundle signed with a certificate ("invalid
# Info.plist"). Relink when the plist changes and re-sign ad hoc after
# every link. build-pkg.sh signs the installed copy with the Developer ID.
set_target_properties(tirage_pde PROPERTIES LINK_DEPENDS ${CMAKE_BINARY_DIR}/PDE-Info.plist)
find_program(CODESIGN codesign)
if(CODESIGN)
  add_custom_command(TARGET tirage_pde POST_BUILD
    COMMAND ${CODESIGN} --force --sign - $<TARGET_BUNDLE_DIR:tirage_pde>
    COMMENT "Signing TirageRIPPDE.plugin ad hoc" VERBATIM)
endif()
install(TARGETS tirage_pde LIBRARY DESTINATION plugin)

add_executable(test-pde test/tests/test-pde.m)
target_compile_options(test-pde PRIVATE -fobjc-arc -Wno-deprecated-declarations)
target_link_libraries(test-pde PRIVATE "-framework Cocoa" "-framework ApplicationServices" ${CUPS_LIBRARY})
add_dependencies(test-pde tirage_pde tirage-genppd)
add_test(NAME pde_panel COMMAND test-pde $<TARGET_BUNDLE_DIR:tirage_pde> $<TARGET_FILE:tirage-genppd>
         ${CMAKE_CURRENT_SOURCE_DIR}/test/fixtures)
set_tests_properties(pde_panel PROPERTIES ENVIRONMENT "STP_DATA_PATH=${TIRAGE_XML_DIR}")

install(FILES docs/TESTPATTERN_RU.txt DESTINATION ${TIRAGE_BUNDLE}/Resources)
install(DIRECTORY src/testpattern/samples/ DESTINATION ${TIRAGE_BUNDLE}/Resources/patterns FILES_MATCHING PATTERN "*.tp")
