/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * VirageRIP contributions; original authorship notices follow. */

/*
 * virage-genppd — generate a TirageRIP PPD for one Epson driver.
 *   virage-genppd --driver ID [--output FILE] [--queue NAME] [--curves-dir DIR]
 *                 [--filter-dir DIR] [--curves-root DIR] [--icon PATH] [--pde BUNDLE] [--datadir DIR]
 *                 [--skipped FILE]
 * --skipped writes the profiles the driver refuses to FILE, in the format of
 * the list tirage-queue keeps for the print dialog pane (tirage-ppd.h).
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <tirage/tirage.h>
#include <tirage/tirage-ppd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <getopt.h>

int
main(int argc, char **argv)
{
  static struct option longopts[] = {
    {"driver", 1, 0, 'd'}, {"output", 1, 0, 'o'}, {"queue", 1, 0, 'q'},
    {"curves-dir", 1, 0, 'c'}, {"filter-dir", 1, 0, 'f'}, {"curves-root", 1, 0, 'r'},
    {"icon", 1, 0, 'i'}, {"pde", 1, 0, 'p'}, {"datadir", 1, 0, 'D'}, {"skipped", 1, 0, 's'},
    {"format", 1, 0, 'F'}, {"help", 0, 0, 'h'}, {0, 0, 0, 0}
  };
  const char *driver = NULL, *output = NULL, *datadir = NULL, *skipped = NULL;
  const char *format = "native";
  tirage_ppd_options_t o;
  int c;
  char err[256];
  FILE *fp = stdout;

  memset(&o, 0, sizeof o);
  while ((c = getopt_long(argc, argv, "d:o:q:c:h", longopts, NULL)) != -1)
    switch (c)
      {
      case 'd': driver = optarg; break;
      case 'F': format = optarg; break;
      case 'o': output = optarg; break;
      case 'q': o.queue = optarg; break;
      case 'c': o.curves_dir = optarg; break;
      case 'f': o.filter_dir = optarg; break;
      case 'r': o.curves_root = optarg; break;
      case 'i': o.icon = optarg; break;
      case 'p': o.pde = optarg; break;
      case 'D': datadir = optarg; break;
      case 's': skipped = optarg; break;
      default:
	fprintf(stderr, "usage: virage-genppd --driver ID [--output FILE] [--queue NAME] "
		"[--curves-dir DIR] [--filter-dir DIR] [--curves-root DIR] [--icon PATH] [--pde BUNDLE] [--datadir DIR] "
		"[--skipped FILE]\n");
	return 2;
      }
  if (strcmp(format, "native") && strcmp(format, "qtr"))
    { fprintf(stderr, "virage-genppd: --format must be native or qtr\n"); return 2; }
  if (!driver)
    {
      fprintf(stderr, "virage-genppd: --driver is required\n");
      return 2;
    }
  if (tirage_init(datadir) < 0)
    {
      fprintf(stderr, "virage-genppd: cannot initialise the core\n");
      return 1;
    }
  if (output && !(fp = fopen(output, "w")))
    {
      fprintf(stderr, "virage-genppd: cannot write %s\n", output);
      return 1;
    }
  if (skipped && !(o.skipped = fopen(skipped, "w")))
    {
      fprintf(stderr, "virage-genppd: cannot write %s\n", skipped);
      return 1;
    }
  if ((!strcmp(format, "qtr") ? tirage_ppd_write_qtr(fp, driver, &o, err, sizeof err)
                                 : tirage_ppd_write(fp, driver, &o, err, sizeof err)) < 0)
    {
      fprintf(stderr, "virage-genppd: %s\n", err);
      return 1;
    }
  if (fp != stdout)
    fclose(fp);
  if (o.skipped)
    fclose(o.skipped);
  return 0;
}
