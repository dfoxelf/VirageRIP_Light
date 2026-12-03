/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * VirageRIP calibration-limit contributions; upstream notices follow. */
/*
 * tirage-job.c — configure the escp2 raw path, apply LUTs per row, print.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <tirage/tirage.h>
#include <gutenprint/escp2-api.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <ctype.h>
#include "mode_density.h"

#define ERR(...) do { if (err && errlen) snprintf(err, errlen, __VA_ARGS__); } while (0)

struct tirage_job
{
  stp_vars_t *v;
  const stp_printer_t *printer;
  const tirage_head_t *head;
  const tirage_curveset_t *cs;
  int cs_strict;
  tirage_lut_t *lut;
  int lut_mode;                 /* 0 none, 1 curve set, 2 identity slot, 3 no curves,
                                   4 calibration image (chart names the ink) */
  int cal_slot;
  int calibration_limit;
  int cal_order[64];            /* mode 4: raw slot per chart ink number */
  int n_cal_inks;
  unsigned long unmapped;       /* mode 4: pixels naming an ink the head lacks */
  stp_string_list_t *explicit;  /* options set by the caller */
  tirage_log_fn log;
  void *logctx;
  /* per print */
  const tirage_source_t *src;
  unsigned char *rowbuf;
  unsigned short *demand;
  unsigned long nonneutral;
  int rows_failed;
  int (*cancel_requested)(void *);
  void *cancel_context;
  int cancelled;
  double mode_density;
  stp_image_t image;
  tirage_write_fn write;
  void *wctx;
  int job_started;
};

static void
logf_(tirage_job_t *job, const char *fmt, ...)
{
  char buf[512];
  va_list ap;
  va_start(ap, fmt);
  vsnprintf(buf, sizeof buf, fmt, ap);
  va_end(ap);
  if (job->log)
    job->log(job->logctx, buf);
  else
    fprintf(stderr, "%s\n", buf);
}

/* ---- source helpers ---------------------------------------------------- */

int
tirage_source_channels(const tirage_source_t *src)
{
  switch (src->type)
    {
    case TIRAGE_SRC_GRAY8: case TIRAGE_SRC_GRAY16:
    case TIRAGE_SRC_K8: case TIRAGE_SRC_K16: return 1;
    case TIRAGE_SRC_RGB8: case TIRAGE_SRC_RGB16: return 3;
    case TIRAGE_SRC_CMYK8: case TIRAGE_SRC_CMYK16:
    case TIRAGE_SRC_KCMY8: case TIRAGE_SRC_KCMY16: return 4;
    case TIRAGE_SRC_RAW16: return src->channels;
    }
  return 0;
}

static int
source_bytes_per_sample(const tirage_source_t *src)
{
  switch (src->type)
    {
    case TIRAGE_SRC_GRAY8: case TIRAGE_SRC_RGB8: case TIRAGE_SRC_K8:
    case TIRAGE_SRC_CMYK8: case TIRAGE_SRC_KCMY8: return 1;
    default: return 2;
    }
}

size_t
tirage_source_row_bytes(const tirage_source_t *src)
{
  return (size_t) src->width * tirage_source_channels(src) * source_bytes_per_sample(src);
}

static int
source_input_count(const tirage_source_t *src)
{
  switch (src->type)
    {
    case TIRAGE_SRC_CMYK8: case TIRAGE_SRC_CMYK16:
    case TIRAGE_SRC_KCMY8: case TIRAGE_SRC_KCMY16: return 4;
    case TIRAGE_SRC_RAW16: return 0;
    default: return 1;
    }
}

/* ---- job lifecycle ----------------------------------------------------- */

static void
job_errfunc(void *data, const char *buf, size_t bytes)
{
  tirage_job_t *job = data;
  char tmp[512];
  size_t n = bytes < sizeof tmp - 1 ? bytes : sizeof tmp - 1;
  memcpy(tmp, buf, n);
  tmp[n] = '\0';
  while (n && (tmp[n - 1] == '\n' || tmp[n - 1] == '\r'))
    tmp[--n] = '\0';
  if (n)
    logf_(job, "gutenprint: %s", tmp);
}

static void
job_outfunc(void *data, const char *buf, size_t bytes)
{
  tirage_job_t *job = data;
  if (job->write)
    job->write(job->wctx, buf, bytes);
}

tirage_job_t *
tirage_job_create(const char *driver, char *err, size_t errlen)
{
  tirage_job_t *job;
  const stp_printer_t *p = driver ? stp_get_printer_by_driver(driver) : NULL;
  const tirage_head_t *head;
  if (!p)
    {
      ERR("unknown printer driver \"%s\"", driver ? driver : "(null)");
      return NULL;
    }
  head = tirage_head_find(driver, 0);
  if (!head)
    {
      ERR("driver %s has no raw (Extended) inkset in the registry", driver);
      return NULL;
    }
  job = stp_zalloc(sizeof(tirage_job_t));
  job->calibration_limit=100;
  job->printer = p;
  job->head = head;
  job->v = stp_vars_create_copy(stp_printer_get_defaults(p));
  stp_set_printer_defaults(job->v, p);   /* every mandatory option gets its default */
  /* Hardware paper setting: TirageRIP's own entry (curation adds it: no
     media id, no print-method code), so the printer never picks a black ink
     from a media id and keeps its panel paper setting, as QuadToneRIP does.
     An explicit MediaType (tirage-print --media, lp -o) still wins. */
  {
    stp_parameter_t d;
    stp_describe_parameter(job->v, "MediaType", &d);
    if (d.p_type == STP_PARAMETER_TYPE_STRING_LIST && d.bounds.str &&
	stp_string_list_is_present(d.bounds.str, "Tirage"))
      stp_set_string_parameter(job->v, "MediaType", "Tirage");
    stp_parameter_description_destroy(&d);
  }
  job->explicit = stp_string_list_create();
  job->cal_slot = -1;
  stp_set_errfunc(job->v, job_errfunc);
  stp_set_errdata(job->v, job);
  stp_set_outfunc(job->v, job_outfunc);
  stp_set_outdata(job->v, job);
  /* TirageRIP defaults: no OEM black-switch command. */
  {
    stp_parameter_t desc;
    stp_describe_parameter(job->v, "InkSet", &desc);
    if (desc.p_type == STP_PARAMETER_TYPE_STRING_LIST && desc.bounds.str &&
	stp_string_list_is_present(desc.bounds.str, "custom"))
      stp_set_string_parameter(job->v, "InkSet", "custom");
    stp_parameter_description_destroy(&desc);
  }
  return job;
}

void
tirage_job_destroy(tirage_job_t *job)
{
  if (!job)
    return;
  if (job->lut)
    tirage_lut_free(job->lut);
  if (job->explicit)
    stp_string_list_destroy(job->explicit);
  stp_free(job->rowbuf);
  stp_free(job->demand);
  if (job->v)
    stp_vars_destroy(job->v);
  stp_free(job);
}

void
tirage_job_set_log(tirage_job_t *job, tirage_log_fn fn, void *ctx)
{
  job->log = fn;
  job->logctx = ctx;
}

stp_vars_t *
tirage_job_vars(tirage_job_t *job)
{
  return job->v;
}

const tirage_head_t *
tirage_job_head(const tirage_job_t *job)
{
  return job->head;
}

int
tirage_job_set_head_channels(tirage_job_t *job, int channels, char *err, size_t errlen)
{
  const tirage_head_t *h = tirage_head_find(stp_get_driver(job->v), channels);
  if (!h)
    {
      ERR("%s has no %d-channel raw inkset", stp_get_driver(job->v), channels);
      return -1;
    }
  job->head = h;
  return 0;
}

static void
mark_explicit(tirage_job_t *job, const char *name)
{
  if (!stp_string_list_is_present(job->explicit, name))
    stp_string_list_add_string(job->explicit, name, name);
}

static int
set_option_internal(tirage_job_t *job, const char *name, const char *value,
		    int explicit, char *err, size_t errlen)
{
  stp_parameter_t desc;
  int rc = 0;
  stp_describe_parameter(job->v, name, &desc);
  switch (desc.p_type)
    {
    case STP_PARAMETER_TYPE_STRING_LIST:
      if (desc.bounds.str && !stp_string_list_is_present(desc.bounds.str, value))
	{
	  ERR("%s: \"%s\" is not a valid choice", name, value);
	  rc = -1;
	}
      else
	stp_set_string_parameter(job->v, name, value);
      break;
    case STP_PARAMETER_TYPE_DOUBLE:
      {
	char *end;
	double d = strtod(value, &end);
	if (end == value || d < desc.bounds.dbl.lower || d > desc.bounds.dbl.upper)
	  {
	    ERR("%s: value %s out of range %g..%g", name, value,
		desc.bounds.dbl.lower, desc.bounds.dbl.upper);
	    rc = -1;
	  }
	else
	  stp_set_float_parameter(job->v, name, d);
      }
      break;
    case STP_PARAMETER_TYPE_INT:
      {
	char *end;
	long l = strtol(value, &end, 10);
	if (end == value || l < desc.bounds.integer.lower || l > desc.bounds.integer.upper)
	  {
	    ERR("%s: value %s out of range %d..%d", name, value,
		desc.bounds.integer.lower, desc.bounds.integer.upper);
	    rc = -1;
	  }
	else
	  stp_set_int_parameter(job->v, name, (int) l);
      }
      break;
    case STP_PARAMETER_TYPE_DIMENSION:
      stp_set_dimension_parameter(job->v, name, strtod(value, NULL));
      break;
    case STP_PARAMETER_TYPE_BOOLEAN:
      stp_set_boolean_parameter(job->v, name,
				strcasecmp(value, "true") == 0 || strcmp(value, "1") == 0 ||
				strcasecmp(value, "yes") == 0 || strcasecmp(value, "on") == 0);
      break;
    case STP_PARAMETER_TYPE_INVALID:
      ERR("unknown option \"%s\" for %s", name, stp_get_driver(job->v));
      rc = -1;
      break;
    default:
      ERR("option \"%s\" has a type that cannot be set from text", name);
      rc = -1;
    }
  stp_parameter_description_destroy(&desc);
  if (rc == 0 && explicit)
    mark_explicit(job, name);
  return rc;
}

int
tirage_job_set_option(tirage_job_t *job, const char *name, const char *value,
		      char *err, size_t errlen)
{
  return set_option_internal(job, name, value, 1, err, errlen);
}

int
tirage_job_set_black_position(tirage_job_t *job, const char *position, char *err, size_t errlen)
{
  stp_parameter_t desc;
  const char *want = NULL;
  int i, rc = -1;
  if (!position || strcasecmp(position, "Installed") == 0)
    want = "custom";
  else if (strcasecmp(position, "Photo") == 0)
    want = "photo";
  else if (strcasecmp(position, "Matte") == 0)
    want = "matte";
  else
    {
      ERR("black position must be Installed, Photo or Matte (got \"%s\")", position);
      return -1;
    }
  stp_describe_parameter(job->v, "InkSet", &desc);
  if (desc.p_type == STP_PARAMETER_TYPE_STRING_LIST && desc.bounds.str)
    for (i = 0; i < (int) stp_string_list_count(desc.bounds.str); i++)
      {
	const char *n = stp_string_list_param(desc.bounds.str, i)->name;
	char lower[64];
	size_t k;
	for (k = 0; n[k] && k < sizeof lower - 1; k++)
	  lower[k] = (char) tolower((unsigned char) n[k]);
	lower[k] = '\0';
	if ((strcmp(want, "custom") == 0 && strcmp(lower, "custom") == 0) ||
	    (strcmp(want, "custom") != 0 && strstr(lower, want)))
	  {
	    stp_set_string_parameter(job->v, "InkSet", n);
	    mark_explicit(job, "InkSet");
	    rc = 0;
	    break;
	  }
      }
  stp_parameter_description_destroy(&desc);
  if (rc)
    ERR("%s has no ink set for black position %s", stp_get_driver(job->v), position);
  return rc;
}

int
tirage_job_set_page(tirage_job_t *job, const char *name, double w_pt, double h_pt,
		    char *err, size_t errlen)
{
  if (name && strcmp(name, "Custom") != 0)
    {
      stp_dimension_t w, h;
      if (set_option_internal(job, "PageSize", name, 1, err, errlen) < 0)
	return -1;
      stp_get_media_size(job->v, &w, &h);
      if (w > 0)
	stp_set_page_width(job->v, w);
      if (h > 0)
	stp_set_page_height(job->v, h);
      return 0;
    }
  if (w_pt <= 0 || h_pt <= 0)
    {
      ERR("custom page size needs positive width and height");
      return -1;
    }
  stp_set_string_parameter(job->v, "PageSize", "Custom");
  mark_explicit(job, "PageSize");
  stp_set_page_width(job->v, w_pt);
  stp_set_page_height(job->v, h_pt);
  return 0;
}

void
tirage_job_set_placement(tirage_job_t *job, double left_pt, double top_pt,
			 double width_pt, double height_pt)
{
  stp_set_left(job->v, left_pt);
  stp_set_top(job->v, top_pt);
  stp_set_width(job->v, width_pt);
  stp_set_height(job->v, height_pt);
}

void
tirage_job_get_imageable_area(tirage_job_t *job, double *left, double *right,
			      double *bottom, double *top)
{
  stp_dimension_t l, r, b, t;
  stp_get_imageable_area(job->v, &l, &r, &b, &t);
  if (left) *left = l;
  if (right) *right = r;
  if (bottom) *bottom = b;
  if (top) *top = t;
}

void
tirage_job_get_page_size(tirage_job_t *job, double *w_pt, double *h_pt)
{
  stp_dimension_t w, h;
  stp_get_media_size(job->v, &w, &h);
  if (w_pt) *w_pt = w;
  if (h_pt) *h_pt = h;
}

int
tirage_job_get_resolution(tirage_job_t *job, int *xdpi, int *ydpi)
{
  stp_resolution_t x, y;
  stp_describe_resolution(job->v, &x, &y);
  if (x <= 0 || y <= 0)
    return -1;
  if (xdpi) *xdpi = (int) x;
  if (ydpi) *ydpi = (int) y;
  return 0;
}

/* ---- curves ------------------------------------------------------------ */

static void
apply_default(tirage_job_t *job, const char *name, const char *value)
{
  char e[128];
  if (!value || stp_string_list_is_present(job->explicit, name))
    return;
  if (set_option_internal(job, name, value, 0, e, sizeof e) < 0)
    logf_(job, "warning: profile default %s=%s ignored: %s", name, value, e);
}

int
tirage_job_set_curveset(tirage_job_t *job, const tirage_curveset_t *cs, int strict,
			char *err, size_t errlen)
{
  if (!cs)
    {
      ERR("no profile");
      return -1;
    }
  if (strcmp(cs->driver, stp_get_driver(job->v)) != 0)
    {
      ERR("profile \"%s\" is for %s, this job is %s", cs->name, cs->driver,
	  stp_get_driver(job->v));
      return -1;
    }
  if (cs->raw_channels != job->head->channels &&
      tirage_job_set_head_channels(job, cs->raw_channels, err, errlen) < 0)
    return -1;
  if (tirage_curveset_validate(cs, job->head, err, errlen) < 0)
    return -1;
  /* Job defaults carried by the set, unless the caller chose otherwise.
     The set's mediaType and blackPosition are informational only: the
     paper setting is TirageRIP's fixed entry and the black ink is always
     the one installed (no switch command) unless the caller asks. */
  apply_default(job, "Resolution", cs->resolution);
  apply_default(job, "InputSlot", cs->input_slot);
  apply_default(job, "DitherAlgorithm", cs->dither);
  apply_default(job, "PrintingDirection", cs->direction);
  /* Mode check: the set's curves only mean what they mean at their mode. */
  if (cs->resolution)
    {
      const char *res = stp_get_string_parameter(job->v, "Resolution");
      int bits = 0, ink = -1, nd = 0;
      double drops[3];
      char detail[160] = "";
      int mismatch = res && strcmp(res, cs->resolution) != 0;
      if (stp_escp2_get_mode_info(job->v, &bits, &ink, &nd, drops) == 0 &&
	  ((cs->bits > 0 && cs->bits != bits) || (cs->ink_type >= 0 && cs->ink_type != ink)))
	{
	  snprintf(detail, sizeof detail, " (dot mode %d-bit/type %d vs set %d-bit/type %d)",
		   bits, ink, cs->bits, cs->ink_type);
	  mismatch = 1;
	}
      if (mismatch)
	{
	  if (strict)
	    {
	      ERR("profile \"%s\" was made for resolution %s, job uses %s%s",
		  cs->name, cs->resolution, res ? res : "(default)", detail);
	      return -1;
	    }
	  logf_(job, "warning: profile \"%s\" was made for resolution %s, job uses %s%s",
		cs->name, cs->resolution, res ? res : "(default)", detail);
	}
    }
  job->cs = cs;
  job->cs_strict = strict;
  job->lut_mode = 1;
  return 0;
}

int
tirage_job_set_calibration_slot(tirage_job_t *job, const char *slot_name, char *err, size_t errlen)
{
  int idx = tirage_head_slot_index(job->head, slot_name);
  if (idx < 0)
    idx = tirage_head_slot_index_qtr(job->head, slot_name);
  if (idx < 0)
    {
      ERR("\"%s\" is not a slot of %s (%s)", slot_name ? slot_name : "(null)",
	  job->head->driver, job->head->qtr_header);
      return -1;
    }
  job->cal_slot = idx;
  job->lut_mode = 2;
  job->cs = NULL;
  return 0;
}

void
tirage_job_set_no_curves(tirage_job_t *job)
{
  job->lut_mode = 3;
  job->cs = NULL;
}

void
tirage_job_set_calibration_image(tirage_job_t *job)
{
  job->lut_mode = 4;
  job->cs = NULL;
  job->unmapped = 0;
}

const char *
tirage_job_calibration_order(tirage_job_t *job, char *buf, size_t len)
{
  return tirage_head_qtr_order_string(job->head, buf, len, " ");
}

unsigned long
tirage_job_unmapped_pixels(const tirage_job_t *job)
{
  return job->unmapped;
}

const tirage_lut_t *
tirage_job_lut(const tirage_job_t *job)
{
  return job->lut;
}

unsigned long
tirage_job_nonneutral_pixels(const tirage_job_t *job)
{
  return job->nonneutral;
}

static int
build_lut_for_source(tirage_job_t *job, const tirage_source_t *src, char *err, size_t errlen)
{
  int ni = source_input_count(src);
  if (job->lut)
    {
      tirage_lut_free(job->lut);
      job->lut = NULL;
    }
  if (ni == 0)
    return 0;                       /* RAW16: pass-through */
  switch (job->lut_mode)
    {
    case 1:
      {
	static const char *const gray[1] = { "Gray" };
	static const char *const cmyk[4] = { "Cyan", "Magenta", "Yellow", "Black" };
	const char *mode = job->cs->mode ? job->cs->mode : "grayscale";
	if ((ni == 1 && strcmp(mode, "grayscale") != 0) || (ni == 4 && strcmp(mode, "cmyk") != 0))
	  {
	    ERR("profile \"%s\" is a %s profile; set the Print Mode to %s", job->cs->name, mode,
		strcmp(mode, "cmyk") == 0 ? "CMYK" : "Grayscale");
	    return -1;
	  }
	job->lut = tirage_lut_build(job->cs, job->head, ni == 4 ? cmyk : gray, ni, err, errlen);
	return job->lut ? 0 : -1;
      }
    case 2:
      if (ni != 1)
	{
	  ERR("calibration slot mode needs a single-channel source");
	  return -1;
	}
      job->lut = tirage_lut_identity(job->head, job->cal_slot);
      return 0;
    case 3:
      if (ni != 1)
	{
	  ERR("no-curves mode needs a single-channel source");
	  return -1;
	}
      job->lut = tirage_lut_identity(job->head, -1);
      return 0;
    case 4:
      if (tirage_source_channels(src) != 3)
	{
	  ERR("the calibration image mode needs an RGB ink-separation chart (this source has %d channels)",
	      tirage_source_channels(src));
	  return -1;
	}
      job->n_cal_inks = tirage_head_qtr_order(job->head, job->cal_order, 64);
      return 0;
    default:
      ERR("no profile selected (use a profile, a calibration slot, or no-curves)");
      return -1;
    }
}

/* ---- stp_image_t adapter ------------------------------------------------ */

static void image_init(stp_image_t *image) { (void) image; }
static void image_reset(stp_image_t *image) { (void) image; }
static const char *image_appname(stp_image_t *image) { (void) image; return "VirageRIP"; }
static void image_conclude(stp_image_t *image) { (void) image; }

static int
image_width(stp_image_t *image)
{
  tirage_job_t *job = image->rep;
  return job->src->width;
}

static int
image_height(stp_image_t *image)
{
  tirage_job_t *job = image->rep;
  return job->src->height;
}

int tirage_job_set_calibration_limit(tirage_job_t *job,int percent) {
  if(!job||percent<0||percent>100)return -1;
  job->calibration_limit=percent;return 0;
}
static void apply_calibration_limit(tirage_job_t *job,unsigned char *data,size_t bytes) {
  if(job->calibration_limit==100)return;
  unsigned short *p=(unsigned short *)data;
  for(size_t i=0;i<bytes/2;i++)p[i]=(unsigned short)((unsigned)p[i]*job->calibration_limit/100);
}

void tirage_job_set_cancel_callback(tirage_job_t *job,int (*callback)(void *),void *context) {
  job->cancel_requested=callback;job->cancel_context=context;
}
static stp_image_status_t
image_get_row(stp_image_t *image, unsigned char *data, size_t byte_limit, int row)
{
  tirage_job_t *job = image->rep;
  const tirage_source_t *src = job->src;
  int w = src->width;
  size_t need = (size_t) w * job->head->channels * 2;
  if (byte_limit < need)
    {
      logf_(job, "error: Gutenprint asked for %lu bytes per row, need %lu",
	    (unsigned long) byte_limit, (unsigned long) need);
      return STP_IMAGE_STATUS_ABORT;
    }
  if (row < 0 || row >= src->height)
    {
      memset(data, 0, need);
      return STP_IMAGE_STATUS_OK;
    }
  if(job->cancelled || (job->cancel_requested && job->cancel_requested(job->cancel_context))) {
    job->cancelled=1;
    return STP_IMAGE_STATUS_ABORT;
  }
  if (src->get_row(src->ctx, row, job->rowbuf, tirage_source_row_bytes(src)) != 0)
    {
      job->rows_failed++;
      return STP_IMAGE_STATUS_ABORT;
    }
  if (job->lut_mode == 4)
    {
      if (src->type == TIRAGE_SRC_RGB8)
	tirage_calimage_row8(job->rowbuf, w, job->cal_order, job->n_cal_inks, job->head->channels,
			     (unsigned short *) data, &job->unmapped);
      else
	tirage_calimage_row16((unsigned short *) job->rowbuf, w, job->cal_order, job->n_cal_inks,
			      job->head->channels, (unsigned short *) data, &job->unmapped);
      apply_calibration_limit(job,data,need);
      virage_scale_mode_density((unsigned short *)data,need/2,job->mode_density);
      return STP_IMAGE_STATUS_OK;
    }
  switch (src->type)
    {
    case TIRAGE_SRC_RAW16:
      memcpy(data, job->rowbuf, need);
      return STP_IMAGE_STATUS_OK;
    case TIRAGE_SRC_GRAY8:
      tirage_demand_from_gray8(job->rowbuf, job->demand, w); break;
    case TIRAGE_SRC_GRAY16:
      tirage_demand_from_gray16((unsigned short *) job->rowbuf, job->demand, w); break;
    case TIRAGE_SRC_RGB8:
      tirage_demand_from_rgb8(job->rowbuf, job->demand, w, &job->nonneutral); break;
    case TIRAGE_SRC_RGB16:
      tirage_demand_from_rgb16((unsigned short *) job->rowbuf, job->demand, w, &job->nonneutral); break;
    case TIRAGE_SRC_K8:
      tirage_demand_from_k8(job->rowbuf, job->demand, w); break;
    case TIRAGE_SRC_K16:
      tirage_demand_from_k16((unsigned short *) job->rowbuf, job->demand, w); break;
    case TIRAGE_SRC_CMYK8:
      tirage_demand_from_cmyk8(job->rowbuf, job->demand, w, 0); break;
    case TIRAGE_SRC_CMYK16:
      tirage_demand_from_cmyk16((unsigned short *) job->rowbuf, job->demand, w, 0); break;
    case TIRAGE_SRC_KCMY8:
      tirage_demand_from_cmyk8(job->rowbuf, job->demand, w, 1); break;
    case TIRAGE_SRC_KCMY16:
      tirage_demand_from_cmyk16((unsigned short *) job->rowbuf, job->demand, w, 1); break;
    }
  tirage_lut_apply(job->lut, job->demand, (unsigned short *) data, w);
  if(job->lut_mode==2)apply_calibration_limit(job,data,need);
  virage_scale_mode_density((unsigned short *)data,need/2,job->mode_density);
  return STP_IMAGE_STATUS_OK;
}

/* ---- printing ----------------------------------------------------------- */

static int
prepare_page(tirage_job_t *job, const tirage_source_t *src, char *err, size_t errlen)
{
  char buf[16];
  if (src->type == TIRAGE_SRC_RAW16 && src->channels != job->head->channels)
    {
      ERR("RAW16 source has %d channels, head %s has %d", src->channels,
	  job->head->inkset, job->head->channels);
      return -1;
    }
  if (build_lut_for_source(job, src, err, errlen) < 0)
    return -1;
  /* Native calibrated profiles and explicit RAW16 are already in raw device
     units. QUAD and separation charts use resolution-normalized ink demand.
     Raw correction bypasses Gutenprint's usual density adjustment, so apply
     the XML resolution coefficient once, after LUT/calibration limits. */
  job->mode_density=1.0;
  if(virage_needs_mode_density(src->type==TIRAGE_SRC_RAW16,job->lut_mode,
                              job->cs?job->cs->source_format:NULL)) {
    if(virage_escp2_get_mode_density(job->v,&job->mode_density)<0){ERR("Missing or invalid resolution ink density");return -1;}
    logf_(job,"INK mode_density=%.12g applied_once=1 source=%s",job->mode_density,
          job->lut_mode==1?"quad":"calibration");
  }
  /* Per-slot darkness for the dither, when the profile states it (custom
     ink sets: the driver's stock table is indexed by the OEM order). */
  if (job->lut && job->lut->darkness_known)
    {
      /* stp_array addresses (x_size * x) + y, so a 1 x N array holds one
	 value per raw channel at (0, i). */
      stp_array_t *a = stp_array_create(1, job->head->channels);
      int s;
      for (s = 0; s < job->head->channels; s++)
	stp_array_set_point(a, 0, s, job->lut->darkness[s]);
      stp_set_array_parameter(job->v, "RawChannelDarkness", a);
      stp_array_destroy(a);
    }
  else
    stp_clear_array_parameter(job->v, "RawChannelDarkness");
  /* Segmented RAW reserves high bits for explicit drop codes; LUT and
     calibration rows instead contain ordinary 0..65535 tonal ink demand. */
  stp_set_boolean_parameter(job->v,"RawTonalInput",src->type!=TIRAGE_SRC_RAW16);
  const char *algorithm=stp_get_string_parameter(job->v,"DitherAlgorithm");
  if(src->type!=TIRAGE_SRC_RAW16 && algorithm &&
     (!strcmp(algorithm,"Segmented")||!strcmp(algorithm,"SegmentedNew")))
    logf_(job,"DITHER requested=%s effective=%s input=tonal16 conversion=drop-volume-and-coverage",
          algorithm,algorithm);
  /* The raw-path lock (never overridable by options). */
  stp_set_string_parameter(job->v, "InputImageType", "Raw");
  stp_set_string_parameter(job->v, "ChannelBitDepth", "16");
  snprintf(buf, sizeof buf, "%d", job->head->channels);
  stp_set_string_parameter(job->v, "RawChannels", buf);
  stp_set_string_parameter(job->v, "ColorCorrection", "Raw");
  stp_set_string_parameter(job->v, "PrintingMode", "Color");
  stp_set_string_parameter(job->v, "Quality", "None");
  stp_set_string_parameter(job->v, "ImageType", "None");
  stp_set_string_parameter(job->v, "JobMode", "Job");
  stp_set_float_parameter(job->v, "Density", 1.0);
  /* Registry self-check: the driver must agree on the slot order. */
  {
    stp_parameter_t desc;
    int i, ok = 1;
    stp_describe_parameter(job->v, "RawChannelNames", &desc);
    if (desc.p_type != STP_PARAMETER_TYPE_STRING_LIST || !desc.bounds.str ||
	(int) stp_string_list_count(desc.bounds.str) != job->head->channels)
      ok = 0;
    else
      for (i = 0; i < job->head->channels; i++)
	if (strcmp(stp_string_list_param(desc.bounds.str, i)->name, job->head->slots[i].name))
	  ok = 0;
    stp_parameter_description_destroy(&desc);
    if (!ok)
      {
	ERR("driver slot order disagrees with the head registry for %s/%s",
	    job->head->driver, job->head->inkset);
	return -1;
      }
  }
  stp_free(job->rowbuf);
  stp_free(job->demand);
  job->rowbuf = stp_zalloc(tirage_source_row_bytes(src) + 16);
  job->demand = stp_zalloc((size_t) src->width * 4 * sizeof(unsigned short) + 16);
  job->src = src;
  job->image.init = image_init;
  job->image.reset = image_reset;
  job->image.width = image_width;
  job->image.height = image_height;
  job->image.get_row = image_get_row;
  job->image.get_appname = image_appname;
  job->image.conclude = image_conclude;
  job->image.rep = job;
  /* Fill anything still unset (defaults can depend on other choices). */
  stp_set_printer_defaults_soft(job->v, job->printer);
  if (stp_verify(job->v) != 1)
    {
      ERR("Gutenprint rejected the job settings (see log)");
      return -1;
    }
  return 0;
}

int
tirage_job_begin(tirage_job_t *job, const tirage_source_t *first, tirage_write_fn write,
		 void *wctx, char *err, size_t errlen)
{
  job->cancelled=0;job->rows_failed=0;
  job->write = write;
  job->wctx = wctx;
  if (prepare_page(job, first, err, errlen) < 0)
    return -1;
  if (stp_start_job(job->v, &job->image) != 1)
    {
      ERR("stp_start_job failed");
      return -1;
    }
  job->job_started = 1;
  return 0;
}

int
tirage_job_page(tirage_job_t *job, const tirage_source_t *src, char *err, size_t errlen)
{
  int rc;
  if (prepare_page(job, src, err, errlen) < 0)
    return -1;
  rc = stp_print(job->v, &job->image);
  if(job->cancelled && rc==2 && !job->rows_failed)return 1;
  if (rc != 1)
    {
      ERR("stp_print returned %d%s", rc, job->rows_failed ? " (source row read failed)" : "");
      return -1;
    }
  return 0;
}

int
tirage_job_end(tirage_job_t *job, char *err, size_t errlen)
{
  if (!job->job_started)
    return 0;
  job->job_started = 0;
  if (stp_end_job(job->v, &job->image) != 1)
    {
      ERR("stp_end_job failed");
      return -1;
    }
  return 0;
}

int
tirage_job_print(tirage_job_t *job, const tirage_source_t *src, tirage_write_fn write,
		 void *wctx, char *err, size_t errlen)
{
  if (tirage_job_begin(job, src, write, wctx, err, errlen) < 0)
    return -1;
  int page_result=tirage_job_page(job, src, err, errlen);
  if (page_result < 0)
    {
      char e2[64];
      tirage_job_end(job, e2, sizeof e2);
      return -1;
    }
  if(tirage_job_end(job, err, errlen)<0)return -1;
  return page_result;
}

int
tirage_job_dump_luts(tirage_job_t *job, FILE *fp, int step)
{
  int i, s;
  unsigned k;
  if (!job->lut)
    return -1;
  if (step < 1)
    step = 1;
  fprintf(fp, "input\tslot\tdemand\tvalue\n");
  for (i = 0; i < job->lut->n_inputs; i++)
    for (s = 0; s < job->lut->n_slots; s++)
      {
	const unsigned short *t = job->lut->table[i][s];
	if (!t)
	  continue;
	for (k = 0; k < 65536; k += (unsigned) step)
	  fprintf(fp, "%s\t%s\t%u\t%u\n", job->lut->input_names[i], job->head->slots[s].name, k, t[k]);
	if ((65535 % step) != 0)
	  fprintf(fp, "%s\t%s\t65535\t%u\n", job->lut->input_names[i], job->head->slots[s].name, t[65535]);
      }
  return 0;
}
