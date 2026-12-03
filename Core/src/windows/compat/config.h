/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * Windows port contributions; original authorship and license notices follow.
 */

/*
 * config.h — hand-written build configuration for the TirageRIP core
 * (Gutenprint 5.3.5 subset, macOS, static single-library build).
 *
 * Replaces the autoconf-generated config.h. Only macros referenced by the
 * surviving sources are defined here; see docs/STRIP-LOG.md.
 */
#ifndef TIRAGE_CONFIG_H
#define TIRAGE_CONFIG_H

/* Package identity (escp2-driver.c debug params, print-version.c, PPDs). */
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

/* CUPS integration. Absolute filter paths are used on macOS because
   /usr/libexec/cups/filter is SIP-protected. */
#define CUPS_PPD_NICKNAME_STRING " - TirageRIP v"
#define CUPS_PPD_PS_LEVEL  3
#define CUPS_MODELDIR      "/Library/Printers/PPDs/Contents/Resources/TirageRIP/"
#define TIRAGE_INSTALL_ROOT "/Library/Printers/TirageRIP"
#define TIRAGE_FILTER_DIR  TIRAGE_INSTALL_ROOT "/TirageRIP.bundle/Contents/MacOS"
#define SBINDIR            TIRAGE_FILTER_DIR "/"
#define ENABLE_CUPS_LOAD_SAVE_OPTIONS 1

/* Data path fallback; the build injects PKGXMLDATADIR per configuration. */
#ifndef PKGXMLDATADIR
#define PKGXMLDATADIR      TIRAGE_INSTALL_ROOT "/TirageRIP.bundle/Contents/Resources/xml"
#endif

/* Platform features (macOS SDK). */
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
