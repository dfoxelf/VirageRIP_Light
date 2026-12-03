/*
 * rastertotirage — CUPS raster filter for TirageRIP.
 *
 *   rastertotirage job-id user title copies options [file]
 *
 * Reads the queue's PPD (env PPD), opens the driver named by *TirageDriverId,
 * applies the marked PPD choices (PageSize, InputSlot, Resolution, MediaType,
 * Tirage* and Stp* options), then prints every raster page through the
 * TirageRIP job layer: RGB/W/K rasters are gray jobs run through the
 * selected curve set (or a calibration slot), CMYK/KCMY rasters use the
 * set's four inputs, and DeviceN rasters (the app-direct path) pass their
 * 16-bit slot values straight through.
 *
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifdef HAVE_CONFIG_H
#include <config.h>
#endif
#include <tirage/tirage.h>
#include <cups/cups.h>
#include <cups/ppd.h>
#include <cups/raster.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>
#include <fcntl.h>
#include <signal.h>
#include <limits.h>
#include <sys/stat.h>

#ifndef TIRAGE_CURVES_ROOT
#define TIRAGE_CURVES_ROOT TIRAGE_INSTALL_ROOT "/Curves"
#endif

typedef struct
{
  cups_raster_t *ras;
  cups_page_header2_t header;
  unsigned row;                 /* next raster row to read */
  unsigned char *line;          /* one full raster line */
  size_t line_bytes;
  /* crop (pixels) */
  unsigned left_px, top_px, width_px, height_px;
  size_t bpp;                   /* bytes per pixel */
  int page;
  int last_percent;
  cups_raster_t *tee;           /* optional CUPS raster copy of the input */
} raster_ctx_t;

static volatile sig_atomic_t cancelled = 0;

static void
on_term(int sig)
{
  (void) sig;
  cancelled = 1;
}

static void
log_line(void *ctx, const char *msg)
{
  (void) ctx;
  if (strncasecmp(msg, "warning", 7) == 0)
    fprintf(stderr, "WARNING: TirageRIP: %s\n", msg);
  else if (strncasecmp(msg, "error", 5) == 0)
    fprintf(stderr, "ERROR: TirageRIP: %s\n", msg);
  else
    fprintf(stderr, "DEBUG: TirageRIP: %s\n", msg);
}

/* Output spooling. By default a page's ESC/P2 stream is held in a
   temporary file until the page is fully rendered and only then sent to
   the backend: dithering can be slower than the printer, and a printer
   that runs out of data mid-page stops the head and leaves a band at
   every pause. -o TirageStreaming=Immediate restores streaming as it is
   rendered. */
typedef struct
{
  FILE *tee;       /* optional debug copy of everything */
  FILE *spool;     /* NULL = write straight to stdout */
  unsigned long long spooled;
} out_ctx_t;

static void
write_out(void *ctx, const char *buf, size_t bytes)
{
  out_ctx_t *o = ctx;
  if (o->spool)
    {
      fwrite(buf, 1, bytes, o->spool);
      o->spooled += bytes;
    }
  else
    fwrite(buf, 1, bytes, stdout);
  if (o->tee)
    fwrite(buf, 1, bytes, o->tee);
}

static FILE *
open_spool(void)
{
  const char *tmp = getenv("TMPDIR");
  char path[PATH_MAX];
  int fd;
  FILE *fp;
  snprintf(path, sizeof path, "%s/tirage-spool-XXXXXX", (tmp && *tmp) ? tmp : "/tmp");
  fd = mkstemp(path);
  if (fd < 0)
    return NULL;
  unlink(path);                 /* lives only as long as the descriptor */
  fp = fdopen(fd, "w+b");
  if (!fp)
    close(fd);
  return fp;
}

/* Send everything spooled so far to the backend and empty the spool. */
static int
flush_spool(out_ctx_t *o, int page)
{
  static char buf[1 << 20];
  size_t got;
  int rc = 0;
  if (!o->spool)
    return 0;
  fflush(o->spool);
  rewind(o->spool);
  while ((got = fread(buf, 1, sizeof buf, o->spool)) > 0)
    if (fwrite(buf, 1, got, stdout) != got)
      {
	rc = -1;
	break;
      }
  fflush(stdout);
  if (rc == 0)
    fprintf(stderr, "INFO: TirageRIP: page %d rendered (%.1f MB), sending to the printer\n",
	    page, (double) o->spooled / 1048576.0);
  rewind(o->spool);
  if (ftruncate(fileno(o->spool), 0) != 0)
    rc = -1;
  o->spooled = 0;
  return rc;
}

/* Read raster rows up to and including `row` (relative to the crop). */
static int
raster_get_row(void *vctx, int row, unsigned char *buf, size_t bytes)
{
  raster_ctx_t *r = vctx;
  unsigned want = r->top_px + (unsigned) row;
  int percent;
  if (bytes != (size_t) r->width_px * r->bpp)
    return -1;
  if (want >= r->header.cupsHeight)
    {
      memset(buf, 0, bytes);
      return 0;
    }
  while (r->row <= want && r->row < r->header.cupsHeight)
    {
      if (cupsRasterReadPixels(r->ras, r->line, r->header.cupsBytesPerLine) < 1)
	return -1;
      if (r->tee)
	cupsRasterWritePixels(r->tee, r->line, r->header.cupsBytesPerLine);
      r->row++;
    }
  memcpy(buf, r->line + (size_t) r->left_px * r->bpp, bytes);
  percent = (int) (100.0 * (double) r->row / (double) r->header.cupsHeight);
  if (percent >= r->last_percent + 5)
    {
      fprintf(stderr, "ATTR: job-media-progress=%d\n", percent);
      r->last_percent = percent;
    }
  return 0;
}

static void
raster_skip_rest(raster_ctx_t *r)
{
  while (r->row < r->header.cupsHeight)
    {
      if (cupsRasterReadPixels(r->ras, r->line, r->header.cupsBytesPerLine) < 1)
	break;
      if (r->tee)
	cupsRasterWritePixels(r->tee, r->line, r->header.cupsBytesPerLine);
      r->row++;
    }
}

static const char *
ppd_attr(ppd_file_t *ppd, const char *name, const char *deflt)
{
  ppd_attr_t *a = ppdFindAttr(ppd, name, NULL);
  return (a && a->value && *a->value) ? a->value : deflt;
}

/* Marked choice of a PPD option, or the raw -o value, or NULL. */
static const char *
choice_or_option(ppd_file_t *ppd, int num_options, cups_option_t *options, const char *keyword)
{
  const char *val = cupsGetOption(keyword, num_options, options);
  ppd_choice_t *ch;
  if (val && *val)
    return val;
  ch = ppdFindMarkedChoice(ppd, keyword);
  return ch ? ch->choice : NULL;
}

/* PPD Resolution choice (e.g. 1440x720dpi) -> driver resolution name. */
static const char *
map_resolution(ppd_file_t *ppd, const char *choice, char *buf, size_t n)
{
  ppd_attr_t *a;
  for (a = ppdFindAttr(ppd, "TirageResolutionMap", NULL); a; a = ppdFindNextAttr(ppd, "TirageResolutionMap", NULL))
    {
      char c[48], d[64];
      if (a->value && sscanf(a->value, "%47s %63s", c, d) == 2 && strcmp(c, choice) == 0)
	{
	  snprintf(buf, n, "%s", d);
	  return buf;
	}
    }
  return choice;
}

static int
set_source_type(tirage_source_t *src, const cups_page_header2_t *h, int head_channels, char *err, size_t errlen)
{
  int bits16 = h->cupsBitsPerColor == 16;
  if (h->cupsColorOrder != CUPS_ORDER_CHUNKED)
    {
      snprintf(err, errlen, "raster color order %d not supported (need chunked)", h->cupsColorOrder);
      return -1;
    }
  if (h->cupsBitsPerColor != 8 && h->cupsBitsPerColor != 16)
    {
      snprintf(err, errlen, "raster bits per color %d not supported", h->cupsBitsPerColor);
      return -1;
    }
  switch (h->cupsColorSpace)
    {
    case CUPS_CSPACE_W: case CUPS_CSPACE_SW:
      src->type = bits16 ? TIRAGE_SRC_GRAY16 : TIRAGE_SRC_GRAY8; break;
    case CUPS_CSPACE_K:
      src->type = bits16 ? TIRAGE_SRC_K16 : TIRAGE_SRC_K8; break;
    case CUPS_CSPACE_RGB: case CUPS_CSPACE_SRGB: case CUPS_CSPACE_ADOBERGB:
      src->type = bits16 ? TIRAGE_SRC_RGB16 : TIRAGE_SRC_RGB8; break;
    case CUPS_CSPACE_CMYK:
      src->type = bits16 ? TIRAGE_SRC_CMYK16 : TIRAGE_SRC_CMYK8; break;
    case CUPS_CSPACE_KCMY:
      src->type = bits16 ? TIRAGE_SRC_KCMY16 : TIRAGE_SRC_KCMY8; break;
    default:
      if (h->cupsColorSpace >= CUPS_CSPACE_DEVICE1 && h->cupsColorSpace <= CUPS_CSPACE_DEVICEF)
	{
	  int n = (int) h->cupsColorSpace - CUPS_CSPACE_DEVICE1 + 1;
	  if (!bits16)
	    {
	      snprintf(err, errlen, "DeviceN raster must be 16-bit");
	      return -1;
	    }
	  if (n != head_channels || (int) h->cupsNumColors != n)
	    {
	      snprintf(err, errlen, "DeviceN raster has %d channels (cupsNumColors %u), head has %d",
		       n, h->cupsNumColors, head_channels);
	      return -1;
	    }
	  src->type = TIRAGE_SRC_RAW16;
	  src->channels = n;
	  break;
	}
      snprintf(err, errlen, "raster colorspace %d not supported", h->cupsColorSpace);
      return -1;
    }
  return 0;
}

int
main(int argc, char **argv)
{
  const char *ppdfile, *driver, *curves_root, *queue, *val;
  char ppd_res[64] = "";
  char *res_fallback = NULL;
  ppd_file_t *ppd;
  int num_options, fd = 0, rc = 0, i;
  cups_option_t *options;
  ppd_size_t *size;
  tirage_job_t *job;
  tirage_curveset_t *cs = NULL;
  raster_ctx_t r;
  tirage_source_t src;
  char err[512];
  int mode_set = 0, strict = 0;
  out_ctx_t out;

  setbuf(stderr, NULL);
  if (argc < 6 || argc > 7)
    {
      fputs("ERROR: usage: rastertotirage job-id user title copies options [file]\n", stderr);
      return 1;
    }
  if (argc == 7)
    {
      fd = open(argv[6], O_RDONLY);
      if (fd < 0)
	{
	  fprintf(stderr, "ERROR: TirageRIP: cannot open %s\n", argv[6]);
	  return 1;
	}
    }
  ppdfile = getenv("PPD");
  if (!ppdfile || !(ppd = ppdOpenFile(ppdfile)))
    {
      fputs("ERROR: TirageRIP: no usable PPD file (env PPD)\n", stderr);
      return 1;
    }
  num_options = cupsParseOptions(argv[5], 0, &options);
  ppdMarkDefaults(ppd);
  cupsMarkOptions(ppd, num_options, options);
  driver = ppd_attr(ppd, "TirageDriverId", ppd_attr(ppd, "StpDriverName", ppd->modelname));
  curves_root = ppd_attr(ppd, "TirageCurvesRoot", TIRAGE_CURVES_ROOT);
  queue = getenv("PRINTER");
  if (!queue || !*queue)
    queue = ppd_attr(ppd, "TirageQueue", "default");

  if (tirage_init(NULL) < 0)
    {
      fprintf(stderr, "ERROR: TirageRIP: cannot initialise the print core (data dir %s)\n",
	      tirage_default_datadir());
      return 1;
    }
  fprintf(stderr, "DEBUG: TirageRIP: %s, driver %s, data %s, queue %s\n", tirage_version(), driver,
	  tirage_default_datadir(), queue);
  job = tirage_job_create(driver, err, sizeof err);
  if (!job)
    {
      fprintf(stderr, "ERROR: TirageRIP: %s\n", err);
      return 1;
    }
  tirage_job_set_log(job, log_line, NULL);

  /* ---- PPD choices -> driver options ---- */
  for (i = 0; i < ppd->num_groups; i++)
    {
      int j;
      for (j = 0; j < ppd->groups[i].num_options; j++)
	{
	  ppd_option_t *o = &ppd->groups[i].options[j];
	  ppd_choice_t *ch = ppdFindMarkedChoice(ppd, o->keyword);
	  const char *kw = o->keyword;
	  if (!ch)
	    continue;
	  if (strcmp(kw, "PageSize") == 0 || strcmp(kw, "PageRegion") == 0 ||
	      strcmp(kw, "ColorModel") == 0 || strncmp(kw, "Tirage", 6) == 0)
	    continue;
	  if (strcmp(kw, "InputSlot") == 0 || strcmp(kw, "MediaType") == 0 || strcmp(kw, "Resolution") == 0)
	    val = kw;
	  /* Resolution: when the job does not name one, the PPD default is
	     only a fallback; a profile that records the resolution it was
	     made for gets it applied later (tirage_job_set_curveset). */
	  if (strcmp(kw, "Resolution") == 0 && !cupsGetOption("Resolution", num_options, options))
	    {
	      snprintf(ppd_res, sizeof ppd_res, "%s", ch->choice);
	      continue;
	    }
	  else if (strncmp(kw, "Stp", 3) == 0)
	    val = kw + 3;
	  else
	    continue;
	  if (strcmp(ch->choice, "None") == 0)
	    continue;
	  {
	    char choice[64], mapped[64];
	    char *p;
	    snprintf(choice, sizeof choice, "%s", ch->choice);
	    if (strcmp(kw, "Resolution") == 0)
	      snprintf(choice, sizeof choice, "%s", map_resolution(ppd, ch->choice, mapped, sizeof mapped));
	    /* float choices were encoded with 'p' for '.' (see tirage-genppd) */
	    if (strncmp(kw, "Stp", 3) == 0)
	      for (p = choice; *p; p++)
		if (*p == 'p' && p > choice && p[1] >= '0' && p[1] <= '9' && p[-1] >= '0' && p[-1] <= '9')
		  *p = '.';
	    /* Paper Feed "<slot>Borderless" = the slot plus full bleed. */
	    if (strcmp(kw, "InputSlot") == 0)
	      {
		size_t cl = strlen(choice);
		if (cl > 10 && strcmp(choice + cl - 10, "Borderless") == 0)
		  {
		    choice[cl - 10] = '\0';
		    if (tirage_job_set_option(job, "FullBleed", "True", err, sizeof err) < 0)
		      fprintf(stderr, "WARNING: TirageRIP: borderless ignored: %s\n", err);
		  }
	      }
	    if (tirage_job_set_option(job, val, choice, err, sizeof err) < 0)
	      fprintf(stderr, "WARNING: TirageRIP: option %s=%s ignored: %s\n", kw, ch->choice, err);
	  }
	}
    }
  /* Explicit -o overrides for driver options (e.g. -o Resolution=2880x1440sw). */
  for (i = 0; i < num_options; i++)
    {
      const char *n = options[i].name;
      if (strcmp(n, "Resolution") == 0 || strcmp(n, "MediaType") == 0 || strcmp(n, "InputSlot") == 0)
	{
	  char mapped[64], slot[64];
	  const char *value = strcmp(n, "Resolution") == 0
	    ? map_resolution(ppd, options[i].value, mapped, sizeof mapped) : options[i].value;
	  if (strcmp(n, "InputSlot") == 0)
	    {
	      size_t cl = strlen(value);
	      snprintf(slot, sizeof slot, "%s", value);
	      if (cl > 10 && cl < sizeof slot && strcmp(value + cl - 10, "Borderless") == 0)
		{
		  slot[cl - 10] = '\0';
		  tirage_job_set_option(job, "FullBleed", "True", err, sizeof err);
		}
	      value = slot;
	    }
	  if (tirage_job_set_option(job, n, value, err, sizeof err) < 0)
	    fprintf(stderr, "WARNING: TirageRIP: option %s=%s ignored: %s\n", n, options[i].value, err);
	}
    }
  val = choice_or_option(ppd, num_options, options, "TirageBlackPosition");
  if (val && tirage_job_set_black_position(job, val, err, sizeof err) < 0)
    fprintf(stderr, "WARNING: TirageRIP: %s\n", err);
  val = choice_or_option(ppd, num_options, options, "TirageCurveMismatch");
  strict = val && strcasecmp(val, "Abort") == 0;

  /* ---- resolution fallback: applied after the profile has had its say ---- */
  if (ppd_res[0])
    {
      char mapped[64];
      const char *r = map_resolution(ppd, ppd_res, mapped, sizeof mapped);
      /* Set only if the profile does not carry one; a profile's own
	 resolution is applied by tirage_job_set_curveset as a default. */
      res_fallback = stp_strdup(r);
    }

  /* ---- page size ---- */
  size = ppdPageSize(ppd, NULL);
  if (size && strcmp(size->name, "Custom") != 0)
    rc = tirage_job_set_page(job, size->name, 0, 0, err, sizeof err);
  else if (size)
    rc = tirage_job_set_page(job, "Custom", size->width, size->length, err, sizeof err);
  if (rc < 0)
    fprintf(stderr, "WARNING: TirageRIP: page size: %s\n", err);

  /* ---- curve handling: resolve now, apply on the first page that needs it
     (DeviceN app-direct pages pass their slot values straight through) ---- */
  {
    char path[PATH_MAX];
    const char *cmodel = choice_or_option(ppd, num_options, options, "ColorModel");
    int calibrate = cmodel && strcmp(cmodel, "TirageCalibrate") == 0;
    val = choice_or_option(ppd, num_options, options, "TirageCalSlot");
    if (val && (strcmp(val, "None") == 0 || strcmp(val, "Image") == 0))
      val = NULL;
    if (val)
      {
	/* One ink, grayscale 1:1 (also honoured outside the Calibration mode
	   so "-o TirageCalSlot=LightBlack" keeps working from the command line). */
	if (tirage_job_set_calibration_slot(job, val, err, sizeof err) < 0)
	  {
	    fprintf(stderr, "ERROR: TirageRIP: %s\n", err);
	    return 1;
	  }
	fprintf(stderr, "INFO: TirageRIP: calibration print, %s only, grayscale 1 to 1\n", val);
	mode_set = 1;
      }
    else if (calibrate)
      {
	char order[256];
	tirage_job_set_calibration_image(job);
	fprintf(stderr, "INFO: TirageRIP: calibration print, the chart selects the ink (chart order %s)\n",
		tirage_job_calibration_order(job, order, sizeof order));
	mode_set = 1;
      }
    else
      {
	val = choice_or_option(ppd, num_options, options, "TirageCurveSet");
	if (val && strncmp(val, "Custom.", 7) == 0)
	  val += 7;
	if (val && strcmp(val, "None") != 0 && strcmp(val, "-") != 0)
	  {
	    if (val[0] == '/')
	      {
		char realp[PATH_MAX], realroot[PATH_MAX];
		if (!realpath(val, realp) || !realpath(curves_root, realroot) ||
		    strncmp(realp, realroot, strlen(realroot)) != 0)
		  {
		    fprintf(stderr, "ERROR: TirageRIP: profile path %s is not under %s\n", val, curves_root);
		    return 1;
		  }
		snprintf(path, sizeof path, "%s", realp);
	      }
	    else
	      {
		char dir[PATH_MAX];
		int found;
		if (!tirage_curveset_name_valid(val))
		  {
		    fprintf(stderr, "ERROR: TirageRIP: invalid profile name \"%s\"\n", val);
		    return 1;
		  }
		snprintf(dir, sizeof dir, "%s/%s", curves_root, queue);
		found = tirage_profile_locate(dir, val, path, sizeof path);
		if (found == -2)
		  {
		    /* There, but this filter (CUPS runs it as its own user) may not
		       read it: a file dropped in by hand keeps the owner-only
		       permissions it was saved with. The profiles watcher fixes
		       that within half a minute. */
		    fprintf(stderr, "ERROR: TirageRIP: profile \"%s\" is not readable by the print system "
			    "(file permissions): %s - make it readable (chmod 644) or wait half a minute "
			    "for the TirageRIP watcher to fix it, then print again\n", val, path);
		    return 1;
		  }
		if (found < 0)
		  {
		    fprintf(stderr, "ERROR: TirageRIP: no profile \"%s\" (.tcp, .tiragecurves or .quad) in %s\n", val, dir);
		    return 1;
		  }
	      }
	    cs = tirage_curveset_load_for(path, driver, err, sizeof err);
	    if (!cs)
	      {
		fprintf(stderr, "ERROR: TirageRIP: profile \"%s\": %s\n", val, err);
		return 1;
	      }
	    fprintf(stderr, "INFO: TirageRIP: profile %s (%s)\n", cs->name, path);
	  }
      }
  }

  /* ---- optional diagnostics ----
     Enabled by <curves root>/../Logs/debug.conf. Under cupsd's default strict
     sandbox only $TMPDIR (/private/var/spool/cups/tmp) is writable, so the
     copies land there unless the Logs folder is writable (e.g. after
     `sudo cupsctl Sandboxing=Relaxed` or when run by hand). */
  r.tee = NULL;
  out.tee = NULL;
  out.spool = NULL;
  out.spooled = 0;
  {
    const char *mode = choice_or_option(ppd, num_options, options, "TirageStreaming");
    if (!mode || strcasecmp(mode, "Immediate") != 0)
      {
	out.spool = open_spool();
	if (!out.spool)
	  fputs("WARNING: TirageRIP: cannot spool pages, streaming as rendered\n", stderr);
      }
    else
      fputs("INFO: TirageRIP: streaming as rendered (TirageStreaming=Immediate)\n", stderr);
  }
  {
    struct stat st;
    char gate[PATH_MAX], dir[PATH_MAX], p[PATH_MAX];
    snprintf(gate, sizeof gate, "%s/../Logs/debug.conf", curves_root);
    if (stat(gate, &st) == 0)
      {
	const char *tmp = getenv("TMPDIR");
	int fd;
	snprintf(dir, sizeof dir, "%s/../Logs", curves_root);
	if (access(dir, W_OK) != 0)
	  snprintf(dir, sizeof dir, "%s", tmp && *tmp ? tmp : "/tmp");
	snprintf(p, sizeof p, "%s/tirage-job-%s-in.ras", dir, argv[1]);
	fd = open(p, O_WRONLY | O_CREAT | O_TRUNC, 0644);
	if (fd >= 0)
	  r.tee = cupsRasterOpen(fd, CUPS_RASTER_WRITE);
	snprintf(p, sizeof p, "%s/tirage-job-%s-out.prn", dir, argv[1]);
	out.tee = fopen(p, "wb");
	fprintf(stderr, "DEBUG: TirageRIP: diagnostics enabled by %s; copies in %s\n", gate, dir);
      }
  }

  /* ---- raster pages ---- */
  signal(SIGTERM, on_term);
  r.ras = cupsRasterOpen(fd, CUPS_RASTER_READ);
  if (!r.ras)
    {
      fputs("ERROR: TirageRIP: cannot open the raster stream\n", stderr);
      return 1;
    }
  r.page = 0;
  r.line = NULL;
  r.line_bytes = 0;
  while (!cancelled && cupsRasterReadHeader2(r.ras, &r.header))
    {
      double l, rr, b, t;
      int xres = (int) r.header.HWResolution[0], yres = (int) r.header.HWResolution[1];
      if (r.header.cupsBitsPerPixel == 0 || r.header.cupsBytesPerLine == 0 || r.header.cupsHeight == 0)
	break;
      r.page++;
      fprintf(stderr, "PAGE: %d %d\n", r.page, r.header.NumCopies ? r.header.NumCopies : 1);
      fprintf(stderr, "DEBUG: TirageRIP: page %d: %ux%u px, %u bpc, cspace %d, %dx%d dpi, page %.1fx%.1f pt\n",
	      r.page, r.header.cupsWidth, r.header.cupsHeight, r.header.cupsBitsPerColor,
	      r.header.cupsColorSpace, xres, yres, (double) r.header.PageSize[0], (double) r.header.PageSize[1]);
      if (r.tee)
	cupsRasterWriteHeader2(r.tee, &r.header);
      memset(&src, 0, sizeof src);
      if (set_source_type(&src, &r.header, tirage_job_head(job)->channels, err, sizeof err) < 0)
	{
	  fprintf(stderr, "ERROR: TirageRIP: %s\n", err);
	  rc = 1;
	  break;
	}
      if (res_fallback && (!cs || !cs->resolution))
	{
	  if (tirage_job_set_option(job, "Resolution", res_fallback, err, sizeof err) < 0)
	    fprintf(stderr, "WARNING: TirageRIP: resolution %s ignored: %s\n", res_fallback, err);
	  stp_free(res_fallback);
	  res_fallback = NULL;
	}
      else if (res_fallback && cs && cs->resolution)
	{
	  fprintf(stderr, "INFO: TirageRIP: printing at the profile's resolution %s (dialog default was %s)\n",
		  cs->resolution, res_fallback);
	  stp_free(res_fallback);
	  res_fallback = NULL;
	}
      if (!mode_set && src.type != TIRAGE_SRC_RAW16)
	{
	  if (!cs)
	    {
	      fputs("ERROR: TirageRIP: no profile selected and the Print Mode is not Ink Calibration\n", stderr);
	      rc = 1;
	      break;
	    }
	  if (tirage_job_set_curveset(job, cs, strict, err, sizeof err) < 0)
	    {
	      fprintf(stderr, "ERROR: TirageRIP: profile \"%s\": %s\n", cs->name, err);
	      rc = 1;
	      break;
	    }
	  mode_set = 1;
	}
      /* Custom page size from the raster if the PPD had none, or if the
	 raster was rendered for another size than the marked one: a job or
	 saved preset naming a size this PPD no longer lists leaves the
	 default marked, and the page would be cropped to it. */
      {
	double pw = r.header.cupsPageSize[0] > 0 ? r.header.cupsPageSize[0] : r.header.PageSize[0];
	double ph = r.header.cupsPageSize[1] > 0 ? r.header.cupsPageSize[1] : r.header.PageSize[1];
	if (size && (pw - size->width > 2 || size->width - pw > 2 ||
		     ph - size->length > 2 || size->length - ph > 2))
	  {
	    fprintf(stderr, "INFO: TirageRIP: page %d is %.1f x %.1f pt, not the marked %s (%.1f x %.1f); "
		    "printing it as a custom size\n", r.page, pw, ph, size->name, size->width, size->length);
	    size = NULL;
	  }
	if (!size)
	  tirage_job_set_page(job, "Custom", pw, ph, err, sizeof err);
      }
      /* Crop the page raster to the imageable area and place the image there. */
      tirage_job_get_imageable_area(job, &l, &rr, &b, &t);
      r.bpp = (size_t) r.header.cupsBitsPerPixel / 8;
      r.left_px = (unsigned) (l * xres / 72.0 + 0.5);
      r.top_px = (unsigned) (t * yres / 72.0 + 0.5);
      if (r.left_px >= r.header.cupsWidth) r.left_px = 0;
      if (r.top_px >= r.header.cupsHeight) r.top_px = 0;
      r.width_px = (unsigned) ((rr - l) * xres / 72.0 + 0.5);
      r.height_px = (unsigned) ((b - t) * yres / 72.0 + 0.5);
      if (r.left_px + r.width_px > r.header.cupsWidth) r.width_px = r.header.cupsWidth - r.left_px;
      if (r.top_px + r.height_px > r.header.cupsHeight) r.height_px = r.header.cupsHeight - r.top_px;
      tirage_job_set_placement(job, l, t, r.width_px * 72.0 / xres, r.height_px * 72.0 / yres);
      fprintf(stderr, "DEBUG: TirageRIP: imageable %.1f,%.1f-%.1f,%.1f pt; crop %u,%u %ux%u px\n",
	      l, t, rr, b, r.left_px, r.top_px, r.width_px, r.height_px);
      src.width = (int) r.width_px;
      src.height = (int) r.height_px;
      src.get_row = raster_get_row;
      src.ctx = &r;
      r.row = 0;
      r.last_percent = 0;
      if (r.line_bytes < r.header.cupsBytesPerLine)
	{
	  free(r.line);
	  r.line_bytes = r.header.cupsBytesPerLine;
	  r.line = malloc(r.line_bytes);
	}
      {
	stp_vars_t *v = tirage_job_vars(job);
	stp_set_int_parameter(v, "NumCopies", r.header.NumCopies ? (int) r.header.NumCopies : 1);
	stp_set_int_parameter_active(v, "NumCopies", STP_PARAMETER_ACTIVE);
	stp_set_boolean_parameter(v, "Collate", r.header.Collate);
	stp_set_boolean_parameter_active(v, "Collate", STP_PARAMETER_ACTIVE);
	stp_set_int_parameter(v, "PageNumber", r.page - 1);
      }
      if (r.page == 1)
	rc = tirage_job_begin(job, &src, write_out, &out, err, sizeof err);
      if (rc == 0)
	rc = tirage_job_page(job, &src, err, sizeof err);
      if (rc < 0)
	{
	  fprintf(stderr, "ERROR: TirageRIP: page %d: %s\n", r.page, err);
	  rc = 1;
	  break;
	}
      raster_skip_rest(&r);
      if (flush_spool(&out, r.page) < 0)
	{
	  fputs("ERROR: TirageRIP: cannot send the rendered page to the printer\n", stderr);
	  rc = 1;
	  break;
	}
      fprintf(stderr, "INFO: TirageRIP: page %d done\n", r.page);
    }
  if (r.page > 0 && tirage_job_end(job, err, sizeof err) == 0)
    flush_spool(&out, r.page);           /* the job trailer */
  else if (r.page > 0)
    fprintf(stderr, "WARNING: TirageRIP: %s\n", err);
  if (tirage_job_unmapped_pixels(job))
    fprintf(stderr, "WARNING: TirageRIP: %lu chart pixels named an ink this printer does not have; nothing was printed there\n",
	    tirage_job_unmapped_pixels(job));
  if (tirage_job_nonneutral_pixels(job))
    fprintf(stderr, "WARNING: TirageRIP: %lu non-neutral pixels in a gray job (color management leaked in?)\n",
	    tirage_job_nonneutral_pixels(job));
  cupsRasterClose(r.ras);
  if (r.tee) cupsRasterClose(r.tee);
  if (out.tee) fclose(out.tee);
  if (out.spool) fclose(out.spool);
  if (fd) close(fd);
  free(r.line);
  if (cs) tirage_curveset_free(cs);
  tirage_job_destroy(job);
  cupsFreeOptions(num_options, options);
  ppdClose(ppd);
  fflush(stdout);
  if (cancelled)
    fputs("INFO: TirageRIP: cancelled\n", stderr);
  return rc;
}
