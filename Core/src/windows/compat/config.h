/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * Windows port contributions; original authorship and license notices follow.
 */

/*
 * config.h — hand-written build configuration for the TirageRIP core
 * (Gutenprint 5.3.5 subset, static Windows build).
 *
 * Replaces the autoconf-generated config.h. Only macros referenced by the
 * surviving sources are defined here; see docs/STRIP-LOG.md.
 */
#ifndef TIRAGE_CONFIG_H
#define TIRAGE_CONFIG_H

/* Package identity for the Gutenprint core. */
#define PACKAGE            "tiragerip"
#define PACKAGE_NAME       "TirageRIP Core"
#define PACKAGE_TARNAME    "tiragerip-core"
#define PACKAGE_VERSION    "5.3.5"
#define PACKAGE_STRING     "TirageRIP Core 5.3.5"
#define PACKAGE_BUGREPORT  "richard@richardboutwell.com"
#define VERSION            "5.3.5"
#define GUTENPRINT_RELEASE_VERSION "5.3"
#define GUTENPRINT_BASE_VERSION    "5.3.5"
#define BASE_VERSION       "5.3.5"
#define RELEASE_DATE       "2025-03-11"

/* The Windows executables resolve the installed XML data beside the binary. */
#ifndef PKGXMLDATADIR
#define PKGXMLDATADIR      "xml"
#endif

/* Platform features. */
#define HAVE_LIMITS_H 1
#define HAVE_LOCALE_H 1
#define HAVE_STDARG_H 1
#define HAVE_FCNTL_H 1
#define HAVE_GETOPT_H 1
#define HAVE_GETOPT_LONG 1
/* Windows: HAVE_POLL disabled. */
#define HAVE_DECL_STRDUP 1
#define HAVE_DECL_STRNDUP 1
#define HAVE_SETENV 1
/* Windows: HAVE_LIBZ disabled. */
/* Windows: HAVE_GCC_ATTRIBUTES disabled. */
#if !defined(HAVE_GCC_ATTRIBUTES) && !defined(__attribute__)
#define __attribute__(attr)
#endif

/* Deliberately NOT defined: ENABLE_NLS, MODULE, USE_LTDL, USE_DLOPEN,
   PKGMODULEDIR, HAVE_VARARGS_H, HAVE_LIBREADLINE, HAVE_READLINE_*. */

#endif /* TIRAGE_CONFIG_H */
