/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * VirageRIP additions; original authorship notices follow. */

/*
 * tirage-ppd.h — TirageRIP PPD generation (shared by tirage-genppd and tirage-queue).
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifndef TIRAGE_PPD_H
#define TIRAGE_PPD_H

#include <stdio.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#ifndef TIRAGE_PPD_VERSION
#define TIRAGE_PPD_VERSION "0.1.2"   /* CMake passes the project version */
#endif
#ifndef TIRAGE_CURVES_ROOT
#define TIRAGE_CURVES_ROOT TIRAGE_INSTALL_ROOT "/Curves"
#endif

typedef struct
{
  const char *queue;        /* queue name: *TirageQueue and default curves dir */
  const char *curves_dir;   /* directory scanned for *.tiragecurves (overrides queue) */
  const char *curves_root;  /* default TIRAGE_CURVES_ROOT */
  const char *filter_dir;   /* directory of rastertotirage/commandtoepson */
  const char *icon;         /* .icns path; emitted only if the file exists */
  const char *pde;          /* print dialog extension bundle; emitted only if it exists */
  FILE *skipped;            /* when set, receives the refused profiles (format below) */
} tirage_ppd_options_t;

/* The profiles a queue's PPD leaves out because the driver refuses them.
   tirage-queue keeps the list in this hidden file of the queue's profile
   folder for the print dialog pane, which dims a file listed there while it
   is unchanged. One line per file, three fields separated by tabs: the file
   name, its modification time when it was checked (seconds.nanoseconds,
   st_mtimespec) and the reason. */
#define TIRAGE_PROFILES_SKIPPED ".profiles-skipped"

/* tirage_init() must have been called. Returns 0 or -1 with a message. */
extern int tirage_ppd_write(FILE *fp, const char *driver, const tirage_ppd_options_t *opts,
			    char *err, size_t errlen);

/* VirageRIP compatibility metadata, normalized by the GUI adapter. */
extern int tirage_ppd_write_qtr(FILE *fp, const char *driver, const tirage_ppd_options_t *opts,
                                 char *err, size_t errlen);

#ifdef __cplusplus
}
#endif

#endif /* TIRAGE_PPD_H */
