# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

# libtiff's Deflate codec links the vendored static target.
set(ZLIB_FOUND TRUE)
set(ZLIB_VERSION_STRING "1.4")
set(ZLIB_INCLUDE_DIRS "${TIFF_VENDOR}/zlib")
set(ZLIB_LIBRARIES ZLIB::ZLIB)
