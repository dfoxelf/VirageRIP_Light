/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * Windows port contributions; original authorship and license notices follow.
 */

/* Windows adaptation, 2026-11-14. See docs/windows/PORT_CHANGES.txt. */
/*
 * tirage.c — library initialisation and data-directory discovery.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifdef HAVE_CONFIG_H
#include <config.h>
#endif
#include <tirage/tirage.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <limits.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif

static char datadir_buf[PATH_MAX];

static int
is_dir(const char *p)
{
  struct stat st;
  return p && stat(p, &st) == 0 && S_ISDIR(st.st_mode);
}

const char *
tirage_default_datadir(void)
{
#ifdef _WIN32
  if (tirage_windows_datadir(datadir_buf, sizeof datadir_buf) == 0)
    return datadir_buf;
#endif
  char exe[PATH_MAX];
  uint32_t n = sizeof exe;
#ifdef __APPLE__
  if (_NSGetExecutablePath(exe, &n) == 0)
    {
      char real[PATH_MAX];
      char *slash;
      if (!realpath(exe, real))
	strncpy(real, exe, sizeof real);
      slash = strrchr(real, '/');
      if (slash)
	{
	  *slash = '\0';
	  snprintf(datadir_buf, sizeof datadir_buf, "%s/../Resources/xml", real);
	  if (is_dir(datadir_buf))
	    return datadir_buf;
	  snprintf(datadir_buf, sizeof datadir_buf, "%s/xml", real);
	  if (is_dir(datadir_buf))
	    return datadir_buf;
	}
    }
#else
  (void) n;
#endif
  return stp_get_datadir();
}

int
tirage_init(const char *datadir)
{
  if (!datadir)
    datadir = tirage_default_datadir();
  if (stp_set_datadir(datadir) < 0)
    return -1;
  return stp_init() ? -1 : 0;
}

const char *
tirage_version(void)
{
  return "TirageRIP core 0.1.0 (Gutenprint " VERSION ")";
}
