# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

# Pinned vendored sources: offline builds, static CRT, no runtime Python/DLL.
set(TIFF_VENDOR "${CMAKE_CURRENT_SOURCE_DIR}/../../third_party")
add_library(tirage_zlib STATIC
 "${TIFF_VENDOR}/zlib/adler32.c" "${TIFF_VENDOR}/zlib/crc32.c"
 "${TIFF_VENDOR}/zlib/deflate.c" "${TIFF_VENDOR}/zlib/infback.c"
 "${TIFF_VENDOR}/zlib/inffast.c" "${TIFF_VENDOR}/zlib/inflate.c"
 "${TIFF_VENDOR}/zlib/inftrees.c" "${TIFF_VENDOR}/zlib/trees.c"
 "${TIFF_VENDOR}/zlib/zutil.c" "${TIFF_VENDOR}/zlib/compress.c"
 "${TIFF_VENDOR}/zlib/uncompr.c")
target_include_directories(tirage_zlib PUBLIC "${TIFF_VENDOR}/zlib")
target_compile_definitions(tirage_zlib PRIVATE _CRT_SECURE_NO_WARNINGS)
add_library(ZLIB::ZLIB ALIAS tirage_zlib)
list(PREPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../modules")
set(BUILD_SHARED_LIBS OFF)
foreach(option tiff-tools tiff-tests tiff-contrib tiff-docs tiff-install cxx jpeg old-jpeg jbig lerc lzma zstd webp libdeflate pixarlog ccitt thunder next logluv mdi)
 set(${option} OFF CACHE BOOL "Disabled in the bounded TIFF reader" FORCE)
endforeach()
set(chunky-strip-read ON CACHE BOOL "Bounded compressed scanline reads" FORCE)
set(tiff-static ON CACHE BOOL "Static TIFF" FORCE)
set(zlib ON CACHE BOOL "TIFF Deflate support" FORCE)
add_subdirectory("${TIFF_VENDOR}/libtiff" "${CMAKE_BINARY_DIR}/third_party/libtiff" EXCLUDE_FROM_ALL)
install(FILES "${TIFF_VENDOR}/libtiff/LICENSE.md" DESTINATION licenses RENAME libtiff-LICENSE.md)
install(FILES "${TIFF_VENDOR}/zlib/LICENSE" DESTINATION licenses RENAME zlib-LICENSE.txt)
install(FILES "${TIFF_VENDOR}/SOURCES.json" DESTINATION licenses)
