# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
# Windows port contributions; original authorship and license notices follow.

cmake_minimum_required(VERSION 3.24)
project(VirageRIP VERSION 0.1.0 LANGUAGES C)
if(NOT WIN32)
  message(FATAL_ERROR "VirageRIP Light targets Windows.")
endif()
enable_testing()
add_subdirectory(cmake/windows windows)
