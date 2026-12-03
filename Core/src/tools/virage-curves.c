/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * VirageRIP contributions; original authorship notices follow. */

/*
 * virage-curves — inspect and convert TirageRIP curve sets.
 *   import-quad   QUAD --driver ID --name NAME [--resolution R ...] -o OUT.tiragecurves
 *   import-slotdir DIR --driver ID --name NAME [...] -o OUT.tiragecurves
 *   lint          FILE.tcp|FILE.quad|FILE.tiragecurves [--driver ID]
 *   dump          FILE.tcp|FILE.quad|FILE.tiragecurves [--driver ID]
 * With --driver, lint and dump check the file as the filter does on a queue
 * with that driver; without it, against the printer the file names.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <tirage/tirage.h>
#include <gutenprint/escp2-api.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <getopt.h>
#include <time.h>

static void
usage(void)
{
  fputs("usage: virage-curves import-quad FILE.quad --driver ID --name NAME -o OUT [opts]\n"
	"       virage-curves lint|dump FILE.tcp|FILE.quad|FILE.tiragecurves [--driver ID]\n"
	"       virage-curves import-slotdir DIR --driver ID --name NAME -o OUT [opts]\n"
	"       virage-curves lint FILE.tiragecurves\n"
	"       virage-curves dump FILE.tiragecurves\n"
	"import options: --resolution NAME --media NAME --slot NAME --dither NAME\n"
	"                --direction NAME --black Installed|Photo|Matte --label TEXT\n"
	"                --calibrated  --datadir DIR\n", stderr);
}

static int
finish_import(tirage_curveset_t *cs, const char *out, const char *resolution, const char *media,
	      const char *slot, const char *dither, const char *direction, const char *black,
	      const char *label, int calibrated, const char *datadir)
{
  char err[256];
  time_t now = time(NULL);
  char stamp[64];
  strftime(stamp, sizeof stamp, "%Y-%m-%dT%H:%M:%SZ", gmtime(&now));
  cs->created = stp_strdup(stamp);
  cs->generator = stp_strdup("virage-curves");
  if (label) cs->ink_set_label = stp_strdup(label);
  if (media) cs->media_type = stp_strdup(media);
  if (slot) cs->input_slot = stp_strdup(slot);
  if (dither) cs->dither = stp_strdup(dither);
  if (direction) cs->direction = stp_strdup(direction);
  if (black) cs->black_position = stp_strdup(black);
  cs->calibrated = calibrated;
  if (resolution)
    {
      /* Record the dot-mode triple of that resolution. */
      tirage_job_t *job;
      cs->resolution = stp_strdup(resolution);
      if (tirage_init(datadir) == 0 && (job = tirage_job_create(cs->driver, err, sizeof err)))
	{
	  int bits, ink, nd;
	  double drops[3];
	  if (tirage_job_set_option(job, "Resolution", resolution, err, sizeof err) < 0)
	    {
	      fprintf(stderr, "virage-curves: %s\n", err);
	      tirage_job_destroy(job);
	      return 1;
	    }
	  if (stp_escp2_get_mode_info(tirage_job_vars(job), &bits, &ink, &nd, drops) == 0)
	    {
	      char ds[64];
	      cs->bits = bits;
	      cs->ink_type = ink;
	      snprintf(ds, sizeof ds, "%g %g %g", drops[0], drops[1], drops[2]);
	      cs->drop_sizes = stp_strdup(ds);
	    }
	  tirage_job_destroy(job);
	}
    }
  if (tirage_curveset_write_file(cs, out) < 0)
    {
      fprintf(stderr, "virage-curves: cannot write %s\n", out);
      return 1;
    }
  printf("wrote %s: %s, %d slots on %s (%d channels)\n", out, cs->name,
	 cs->inputs[0].n_slots, cs->driver, cs->raw_channels);
  return 0;
}

static void
dump(const tirage_curveset_t *cs)
{
  int i, j;
  printf("name: %s\ndriver: %s  inkset: %s  rawChannels: %d\n", cs->name, cs->driver,
	 cs->inkset ? cs->inkset : "-", cs->raw_channels);
  printf("resolution: %s  bits: %d  inkType: %d  drops: %s  black: %s  calibrated: %s\n",
	 cs->resolution ? cs->resolution : "-", cs->bits, cs->ink_type,
	 cs->drop_sizes ? cs->drop_sizes : "-", cs->black_position ? cs->black_position : "-",
	 cs->calibrated ? "true" : "false");
  printf("media: %s  slot: %s  dither: %s  direction: %s\n", cs->media_type ? cs->media_type : "-",
	 cs->input_slot ? cs->input_slot : "-", cs->dither ? cs->dither : "-",
	 cs->direction ? cs->direction : "-");
  printf("source: %s (%s)  generator: %s  created: %s\n", cs->source ? cs->source : "-",
	 cs->source_format ? cs->source_format : "-", cs->generator ? cs->generator : "-",
	 cs->created ? cs->created : "-");
  printf("mode: %s  darkness: %s\n", cs->mode ? cs->mode : "-", cs->darkness_known ? "from profile" : "driver table");
  for (i = 0; i < cs->n_channels; i++)
    printf("channel %s: %s (darkness %.2f)\n", cs->channels[i].slot, cs->channels[i].ink, cs->channels[i].darkness);
  for (i = 0; i < cs->n_inputs; i++)
    {
      printf("input %s:\n", cs->inputs[i].name);
      for (j = 0; j < cs->inputs[i].n_slots; j++)
	{
	  const tirage_slot_curve_t *sc = &cs->inputs[i].slots[j];
	  size_t n, k;
	  const double *d = stp_curve_get_data(sc->curve, &n);
	  double mx = 0, sum = 0;
	  int first_nz = -1;
	  for (k = 0; k < n; k++)
	    {
	      if (d[k] > mx) mx = d[k];
	      sum += d[k];
	      if (first_nz < 0 && d[k] > 0) first_nz = (int) k;
	    }
	  printf("  %-16s %3lu pts  max %6.0f  mean %7.1f  first>0 at %d  darkness %.2f\n",
		 sc->name, (unsigned long) n, mx, sum / (double) n, first_nz, sc->darkness);
	}
    }
  if (cs->notes)
    printf("notes:\n%s\n", cs->notes);
}

int
main(int argc, char **argv)
{
  static struct option longopts[] = {
    {"driver", 1, 0, 'd'}, {"name", 1, 0, 'n'}, {"output", 1, 0, 'o'},
    {"resolution", 1, 0, 'r'}, {"media", 1, 0, 'm'}, {"slot", 1, 0, 's'},
    {"dither", 1, 0, 'a'}, {"direction", 1, 0, 'x'}, {"black", 1, 0, 'b'},
    {"label", 1, 0, 'l'}, {"calibrated", 0, 0, 'C'}, {"datadir", 1, 0, 'D'},
    {"help", 0, 0, 'h'}, {0, 0, 0, 0}
  };
  const char *cmd, *file, *driver = NULL, *name = NULL, *out = NULL, *resolution = NULL;
  const char *media = NULL, *slot = NULL, *dither = NULL, *direction = NULL, *black = NULL;
  const char *label = NULL, *datadir = NULL;
  int calibrated = 0, c;
  char err[512];

  if (argc < 3)
    {
      usage();
      return 2;
    }
  cmd = argv[1];
  file = argv[2];
  optind = 3;
  while ((c = getopt_long(argc, argv, "d:n:o:r:h", longopts, NULL)) != -1)
    switch (c)
      {
      case 'd': driver = optarg; break;
      case 'n': name = optarg; break;
      case 'o': out = optarg; break;
      case 'r': resolution = optarg; break;
      case 'm': media = optarg; break;
      case 's': slot = optarg; break;
      case 'a': dither = optarg; break;
      case 'x': direction = optarg; break;
      case 'b': black = optarg; break;
      case 'l': label = optarg; break;
      case 'C': calibrated = 1; break;
      case 'D': datadir = optarg; break;
      default: usage(); return 2;
      }

  if (strcmp(cmd, "import-quad") == 0 || strcmp(cmd, "import-slotdir") == 0)
    {
      tirage_curveset_t *cs;
      int rc;
      if (!driver || !name || !out)
	{
	  usage();
	  return 2;
	}
      if (!tirage_curveset_name_valid(name))
	{
	  fprintf(stderr, "virage-curves: invalid name \"%s\" (letter first, then letters, digits, - or _, max 40)\n", name);
	  return 2;
	}
      cs = strcmp(cmd, "import-quad") == 0
	? tirage_curveset_from_quad_file(file, driver, name, err, sizeof err)
	: tirage_curveset_from_slot_dir(file, driver, name, err, sizeof err);
      if (!cs)
	{
	  fprintf(stderr, "virage-curves: %s\n", err);
	  return 1;
	}
      rc = finish_import(cs, out, resolution, media, slot, dither, direction, black, label,
			 calibrated, datadir);
      tirage_curveset_free(cs);
      return rc;
    }
  if (strcmp(cmd, "lint") == 0 || strcmp(cmd, "dump") == 0)
    {
      /* With --driver, the filter's checks (tirage_curveset_load_checked),
	 which also refuse a .tiragecurves made for another printer. */
      tirage_curveset_t *cs = driver ? tirage_curveset_load_checked(file, driver, err, sizeof err)
				     : tirage_curveset_load(file, err, sizeof err);
      if (!cs)
	{
	  fprintf(stderr, "virage-curves: %s: %s\n", file, err);
	  return 1;
	}
      if (!driver)
	{
	  const tirage_head_t *head = tirage_head_find(cs->driver, cs->raw_channels);
	  if (!head)
	    {
	      fprintf(stderr, "virage-curves: %s: no %d-channel head for %s in the registry\n",
		      file, cs->raw_channels, cs->driver);
	      tirage_curveset_free(cs);
	      return 1;
	    }
	  if (tirage_curveset_validate(cs, head, err, sizeof err) < 0)
	    {
	      fprintf(stderr, "virage-curves: %s: %s\n", file, err);
	      tirage_curveset_free(cs);
	      return 1;
	    }
	}
      if (strcmp(cmd, "dump") == 0)
	dump(cs);
      else
	printf("%s: OK (%s, %s, %d channels, %d input%s)\n", file, cs->name, cs->driver,
	       cs->raw_channels, cs->n_inputs, cs->n_inputs == 1 ? "" : "s");
      tirage_curveset_free(cs);
      return 0;
    }
  usage();
  return 2;
}
