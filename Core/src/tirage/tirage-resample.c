/*
 * tirage-resample.c — streaming raster filters, including fixed 6:5 Lanczos-3, as a
 * tirage_source_t wrapper. See docs and OpenRIP_600family_handoff.md §4.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <tirage/tirage-resample.h>
#include <stdlib.h>
#include <stdint.h>
#include <math.h>
#include <limits.h>
#include <string.h>

#define ERR(...) do { if (err && errlen) snprintf(err, errlen, __VA_ARGS__); } while (0)

#define RS_PHASES 5
#define RS_TAPS   8
#define RS_TAP0  -3            /* offset of tap 0 from base index */
#define RS_Q     14
#define RS_ONE   (1 << RS_Q)

/* Lanczos-3 stretched by 6/5, normalised per phase to 16384 (Q14). */
static const short rs_coef[RS_PHASES][RS_TAPS] = {
  {  254,  -928,  1050, 13512,  3698, -1597,   395,     0 },
  {  101,  -266,  -832, 12189,  6777, -1996,   411,     0 },
  {   11,   204, -1822,  9799,  9799, -1822,   204,    11 },
  {    0,   411, -1996,  6777, 12189,  -832,  -266,   101 },
  {    0,   395, -1597,  3698, 13512,  1050,  -928,   254 },
};

void
tirage_rs65_map(int n, int *base, int *phase)
{
  *phase = n % 5;
  *base = 6 * (n / 5) + *phase;
}

static inline unsigned short
rs_round_clamp(int acc)
{
  acc = (acc + (RS_ONE >> 1)) >> RS_Q;
  return (unsigned short) (acc < 0 ? 0 : (acc > 65535 ? 65535 : acc));
}

void
tirage_rs65_row(const unsigned short *in, int nin, int in_stride,
		unsigned short *out, int nout, int out_stride)
{
  int n;
  for (n = 0; n < nout; n++)
    {
      int b, p, k;
      int acc = 0;
      tirage_rs65_map(n, &b, &p);
      for (k = 0; k < RS_TAPS; k++)
	{
	  int i = b + RS_TAP0 + k;
	  if (i < 0)
	    i = 0;
	  else if (i >= nin)
	    i = nin - 1;
	  acc += (int) rs_coef[p][k] * (int) in[(size_t) i * in_stride];
	}
      out[(size_t) n * out_stride] = rs_round_clamp(acc);
    }
}

void
tirage_rs65_rows(const unsigned short *const rows[8], int phase, unsigned short *out, int count)
{
  const short *c = rs_coef[phase];
  int x, k;
  for (x = 0; x < count; x++)
    {
      int acc = 0;
      for (k = 0; k < RS_TAPS; k++)
	acc += (int) c[k] * (int) rows[k][x];
      out[x] = rs_round_clamp(acc);
    }
}

int
tirage_resample_length(int n_in, int src_ppi, int out_ppi)
{
  if (src_ppi <= 0 || out_ppi <= 0)
    return 0;
  if (out_ppi % src_ppi == 0)
    return n_in * (out_ppi / src_ppi);
  if (2880 % src_ppi == 0 && out_ppi == 2400)
    {
      long n2880 = (long) n_in * (2880 / src_ppi);
      return (int) ((n2880 * 5 + 5) / 6);
    }
  return -1;
}

/* ---- wrapper ---------------------------------------------------------- */

typedef enum { RS_REPLICATE, RS_65, RS_NEAREST, RS_LINEAR, RS_MITCHELL, RS_LANCZOS } rs_mode_t;

static int
nearest_sample(int index, int source_count, int output_count)
{
  return (int) (((2*(uint64_t)index + 1)*source_count) / (2*(uint64_t)output_count));
}

static int
linear_sample(int index, int source_count, int output_count, double *weight)
{
  double center = (index + 0.5) * source_count / output_count - 0.5;
  if (center <= 0 || center >= source_count - 1)
    {
      *weight = 0;
      return center <= 0 ? 0 : source_count - 1;
    }
  int first = (int) center;
  *weight = center - first;
  return first;
}

static unsigned short
interpolate(unsigned short left, unsigned short right, double weight)
{
  return (unsigned short) (left + (right - (double) left) * weight + 0.5);
}

/* The Mitchell-Netravali cubic with B=C=1/3. */
static double
mitchell_weight(double distance)
{
  double x = fabs(distance);
  if (x < 1)
    return (((21*x - 36)*x)*x + 16)/18;
  if (x < 2)
    return (((-7*x + 36)*x - 60)*x + 32)/18;
  return 0;
}

static void
mitchell_samples(int index, int source_count, int output_count, int samples[4], double weights[4])
{
  double center = (index + 0.5) * source_count / output_count - 0.5;
  int base = (int)floor(center);
  for (int tap = 0; tap < 4; tap++)
    {
      int64_t sample = (int64_t)base + tap - 1;
      samples[tap] = sample < 0 ? 0 : (sample >= source_count ? source_count - 1 : (int)sample);
      weights[tap] = mitchell_weight(center - (double)sample);
    }
}

static unsigned short
quantize_sample(double value)
{
  return (unsigned short)(value <= 0 ? 0 : (value >= 65535 ? 65535 : value + 0.5));
}

#define LANCZOS_SCALE 2048
#define LANCZOS_LAST (3 * LANCZOS_SCALE)
#define LANCZOS_PLAN_LIMIT (8u * 1024u * 1024u)

typedef struct {
  double center, scale;
  int first, last;
} lanczos_window_t;

static lanczos_window_t
lanczos_window(int index, int input_count, int output_count)
{
  double scale = fmax(1.0, (double)input_count / output_count);
  double center = (index + 0.5) * input_count / output_count - 0.5;
  return (lanczos_window_t) {
    center, scale,
    (int)fmax(0, ceil(center - 3 * scale)),
    (int)fmin(input_count - 1, floor(center + 3 * scale))
  };
}

static double
lanczos_weight(const double *kernel, const lanczos_window_t *window, int sample)
{
  double phase = fabs(window->center - sample) * LANCZOS_SCALE / window->scale;
  if (phase >= LANCZOS_LAST)
    return 0;
  int index = (int)phase;
  return kernel[index] + (kernel[index + 1] - kernel[index]) * (phase - index);
}

typedef struct {
  size_t offset;
  int first, last;
} lanczos_span_t;

struct tirage_resampler
{
  const tirage_source_t *src;
  tirage_source_t out;
  int channels;
  size_t src_bps;                 /* bytes per sample of the source: 1 or 2 */
  rs_mode_t xmode, ymode;
  int rx, ry;                  /* replication factors to the intermediate grid */
  int win, wmid, wout;         /* source width, intermediate (2880) width, output width */
  int hin, hmid, hout;
  unsigned char *srcrow;       /* one source row as read */
  unsigned short *rowbuf;      /* source row promoted to 16-bit (win*channels) */
  unsigned short *output_row;  /* quantize after filtering when the output is 8-bit */
  double *lanczos_kernel;
  lanczos_span_t *lanczos_spans;
  double *lanczos_weights;
  double *lanczos_accum;
  /* horizontally processed rows cached by source row index */
  int cache_rows;
  int *cache_idx;
  unsigned short **cache;      /* each wout*channels (or win*channels*rx when RS_REPLICATE) */
};

static int
promote_row(tirage_resampler_t *rs, int row)
{
  const tirage_source_t *s = rs->src;
  size_t bytes = tirage_source_row_bytes(s);
  size_t n = (size_t) rs->win * rs->channels, i;
  if (s->get_row(s->ctx, row, rs->srcrow, bytes) != 0)
    return -1;
  if (rs->src_bps == 1)
    for (i = 0; i < n; i++)
      rs->rowbuf[i] = (unsigned short) (rs->srcrow[i] * 257);
  else
    memcpy(rs->rowbuf, rs->srcrow, n * 2);
  return 0;
}

static void
prepare_lanczos(tirage_resampler_t *rs)
{
  const double pi = 3.14159265358979323846;
  rs->lanczos_kernel = stp_zalloc((LANCZOS_LAST + 1) * sizeof(double));
  rs->lanczos_kernel[0] = 1;
  for (int i = 1; i < LANCZOS_LAST; i++)
    {
      double z = pi * i / LANCZOS_SCALE;
      rs->lanczos_kernel[i] = (sin(z) / z) * (sin(z / 3) / (z / 3));
    }

  if (rs->ymode == RS_LANCZOS)
    rs->lanczos_accum = stp_zalloc((size_t)rs->wout * rs->channels * sizeof(double));
  if (rs->xmode != RS_LANCZOS)
    return;

  /* Bound the horizontal coefficient table. Oversize jobs use the same
     filter from the small kernel table, without precomputing every position. */
  if ((size_t)rs->wout > LANCZOS_PLAN_LIMIT / sizeof(lanczos_span_t))
    return;
  size_t budget = (LANCZOS_PLAN_LIMIT - (size_t)rs->wout * sizeof(lanczos_span_t)) / sizeof(double);
  size_t count = 0;
  for (int x = 0; x < rs->wout; x++)
    {
      lanczos_window_t w = lanczos_window(x, rs->win, rs->wout);
      size_t taps = (size_t)(w.last - w.first + 1);
      if (taps > budget - count)
        return;
      count += taps;
    }
  rs->lanczos_spans = stp_zalloc((size_t)rs->wout * sizeof(lanczos_span_t));
  rs->lanczos_weights = stp_zalloc(count * sizeof(double));
  size_t offset = 0;
  for (int x = 0; x < rs->wout; x++)
    {
      lanczos_window_t w = lanczos_window(x, rs->win, rs->wout);
      rs->lanczos_spans[x] = (lanczos_span_t){offset, w.first, w.last};
      double sum = 0;
      for (int i = w.first; i <= w.last; i++)
        {
          double weight = lanczos_weight(rs->lanczos_kernel, &w, i);
          rs->lanczos_weights[offset++] = weight;
          sum += weight;
        }
      for (size_t i = rs->lanczos_spans[x].offset; i < offset; i++)
        rs->lanczos_weights[i] /= sum;
    }
}

static void
lanczos_horizontal(tirage_resampler_t *rs, unsigned short *dst)
{
  for (int x = 0; x < rs->wout; x++)
    {
      if (rs->lanczos_spans)
        {
          const lanczos_span_t *span = &rs->lanczos_spans[x];
          const double *weights = rs->lanczos_weights + span->offset;
          for (int c = 0; c < rs->channels; c++)
            {
              double value = 0;
              for (int i = span->first; i <= span->last; i++)
                value += weights[i - span->first] * rs->rowbuf[(size_t)i * rs->channels + c];
              dst[(size_t)x * rs->channels + c] = quantize_sample(value);
            }
        }
      else
        {
          lanczos_window_t w = lanczos_window(x, rs->win, rs->wout);
          for (int c = 0; c < rs->channels; c++)
            {
              double value = 0, sum = 0;
              for (int i = w.first; i <= w.last; i++)
                {
                  double weight = lanczos_weight(rs->lanczos_kernel, &w, i);
                  value += weight * rs->rowbuf[(size_t)i * rs->channels + c];
                  sum += weight;
                }
              dst[(size_t)x * rs->channels + c] = quantize_sample(value / sum);
            }
        }
    }
}

/* Horizontal pass: source row -> output-width row (16-bit, interleaved). */
static int
hprocess(tirage_resampler_t *rs, int row, unsigned short *dst)
{
  int c, x;
  if (promote_row(rs, row) < 0)
    return -1;
  if (rs->xmode == RS_REPLICATE)
    {
      for (x = 0; x < rs->wout; x++)
	{
	  const unsigned short *p = rs->rowbuf + (size_t) (x / rs->rx) * rs->channels;
	  memcpy(dst + (size_t) x * rs->channels, p, (size_t) rs->channels * 2);
	}
      return 0;
    }
  if (rs->xmode == RS_NEAREST || rs->xmode == RS_LINEAR)
    {
      for (x = 0; x < rs->wout; x++)
        {
          double weight = 0;
          int first = rs->xmode == RS_NEAREST ? nearest_sample(x, rs->win, rs->wout) :
            linear_sample(x, rs->win, rs->wout, &weight);
          const unsigned short *p = rs->rowbuf + (size_t) first * rs->channels;
          unsigned short *q = dst + (size_t) x * rs->channels;
          for (c = 0; c < rs->channels; c++)
            q[c] = weight ? interpolate(p[c], p[c + rs->channels], weight) : p[c];
        }
      return 0;
    }
  if (rs->xmode == RS_MITCHELL)
    {
      for (x = 0; x < rs->wout; x++)
        {
          int samples[4];
          double weights[4];
          mitchell_samples(x, rs->win, rs->wout, samples, weights);
          for (c = 0; c < rs->channels; c++)
            {
              double value = 0;
              for (int tap = 0; tap < 4; tap++)
                value += weights[tap] * rs->rowbuf[(size_t)samples[tap] * rs->channels + c];
              dst[(size_t)x * rs->channels + c] = quantize_sample(value);
            }
        }
      return 0;
    }
  if (rs->xmode == RS_LANCZOS)
    {
      lanczos_horizontal(rs, dst);
      return 0;
    }
  /* replicate to the 2880 grid then 6:5, per channel with strides */
  {
    unsigned short *mid = malloc((size_t) rs->wmid * 2);
    if (!mid)
      return -1;
    for (c = 0; c < rs->channels; c++)
      {
	for (x = 0; x < rs->wmid; x++)
	  mid[x] = rs->rowbuf[(size_t) (x / rs->rx) * rs->channels + c];
	tirage_rs65_row(mid, rs->wmid, 1, dst + c, rs->wout, rs->channels);
      }
    free(mid);
  }
  return 0;
}

static unsigned short *
cached_row(tirage_resampler_t *rs, int src_row)
{
  int slot;
  if (src_row < 0)
    src_row = 0;
  if (src_row >= rs->hin)
    src_row = rs->hin - 1;
  for (slot = 0; slot < rs->cache_rows; slot++)
    if (rs->cache_idx[slot] == src_row)
      break;
  if (slot == rs->cache_rows)
    {
      slot = 0;
      if (hprocess(rs, src_row, rs->cache[slot]) < 0)
        {
          rs->cache_idx[slot] = -1;
          return NULL;
        }
    }

  /* Keep the samples accessed by this output row ahead of older cache entries,
     including when starting a new copy after reaching the final scanline. */
  unsigned short *samples = rs->cache[slot];
  const int last = rs->cache_rows - 1;
  for (; slot < last; slot++)
    {
      rs->cache[slot] = rs->cache[slot + 1];
      rs->cache_idx[slot] = rs->cache_idx[slot + 1];
    }
  rs->cache[last] = samples;
  rs->cache_idx[last] = src_row;
  return samples;
}

static int
out_get_row16(void *ctx, int row, unsigned char *buf, size_t bytes)
{
  tirage_resampler_t *rs = ctx;
  size_t need = (size_t) rs->wout * rs->channels * 2;
  if (bytes != need)
    return -1;
  if (row < 0 || row >= rs->hout)
    {
      memset(buf, 0, bytes);
      return 0;
    }
  if (rs->ymode == RS_REPLICATE)
    {
      unsigned short *r = cached_row(rs, row / rs->ry);
      if (!r)
	return -1;
      memcpy(buf, r, need);
      return 0;
    }
  if (rs->ymode == RS_NEAREST || rs->ymode == RS_LINEAR)
    {
      double weight = 0;
      int first = rs->ymode == RS_NEAREST ? nearest_sample(row, rs->hin, rs->hout) :
        linear_sample(row, rs->hin, rs->hout, &weight);
      const unsigned short *samples = cached_row(rs, first);
      if (!samples)
        return -1;
      memcpy(buf, samples, need);
      if (weight)
        {
          unsigned short *out = (unsigned short *) buf;
          samples = cached_row(rs, first + 1);
          if (!samples)
            return -1;
          for (size_t x = 0; x < need / sizeof(*out); x++)
            out[x] = interpolate(out[x], samples[x], weight);
        }
      return 0;
    }
  if (rs->ymode == RS_MITCHELL)
    {
      int samples[4];
      double weights[4];
      const unsigned short *rows[4];
      unsigned short *out = (unsigned short *)buf;
      mitchell_samples(row, rs->hin, rs->hout, samples, weights);
      for (int tap = 0; tap < 4; tap++)
        {
          rows[tap] = cached_row(rs, samples[tap]);
          if (!rows[tap])
            return -1;
        }
      for (size_t x = 0; x < need / sizeof(*out); x++)
        {
          double value = 0;
          for (int tap = 0; tap < 4; tap++)
            value += weights[tap] * rows[tap][x];
          out[x] = quantize_sample(value);
        }
      return 0;
    }
  if (rs->ymode == RS_LANCZOS)
    {
      lanczos_window_t w = lanczos_window(row, rs->hin, rs->hout);
      size_t count = need / sizeof(unsigned short);
      double sum = 0;
      unsigned short *out = (unsigned short *)buf;
      memset(rs->lanczos_accum, 0, count * sizeof(double));
      for (int i = w.first; i <= w.last; i++)
        {
          const unsigned short *samples = cached_row(rs, i);
          if (!samples)
            return -1;
          double weight = lanczos_weight(rs->lanczos_kernel, &w, i);
          sum += weight;
          for (size_t x = 0; x < count; x++)
            rs->lanczos_accum[x] += weight * samples[x];
        }
      for (size_t x = 0; x < count; x++)
        out[x] = quantize_sample(rs->lanczos_accum[x] / sum);
      return 0;
    }
  {
    int base, phase, k;
    const unsigned short *rows[8];
    tirage_rs65_map(row, &base, &phase);
    for (k = 0; k < 8; k++)
      {
	int mid_row = base + RS_TAP0 + k;          /* 2880-grid row */
	if (mid_row < 0)
	  mid_row = 0;
	else if (mid_row >= rs->hmid)
	  mid_row = rs->hmid - 1;
	rows[k] = cached_row(rs, mid_row / rs->ry);
	if (!rows[k])
	  return -1;
      }
    tirage_rs65_rows(rows, phase, (unsigned short *) buf, rs->wout * rs->channels);
  }
  return 0;
}

static int
out_get_row(void *ctx, int row, unsigned char *buf, size_t bytes)
{
  tirage_resampler_t *rs = ctx;
  if (!rs->output_row)
    return out_get_row16(ctx, row, buf, bytes);
  if (bytes != (size_t)rs->wout * rs->channels ||
      out_get_row16(ctx, row, (unsigned char *)rs->output_row, bytes * 2))
    return -1;
  for (size_t i = 0; i < bytes; i++)
    buf[i] = (unsigned char)((rs->output_row[i] + 128u)/257u);
  return 0;
}

static tirage_source_type_t
promoted_type(tirage_source_type_t t)
{
  switch (t)
    {
    case TIRAGE_SRC_GRAY8: return TIRAGE_SRC_GRAY16;
    case TIRAGE_SRC_RGB8: return TIRAGE_SRC_RGB16;
    case TIRAGE_SRC_K8: return TIRAGE_SRC_K16;
    case TIRAGE_SRC_CMYK8: return TIRAGE_SRC_CMYK16;
    case TIRAGE_SRC_KCMY8: return TIRAGE_SRC_KCMY16;
    default: return t;
    }
}

static tirage_resampler_t *
init_output(tirage_resampler_t *rs, int keep_depth)
{
  const tirage_source_t *src = rs->src;
  rs->srcrow = stp_zalloc(tirage_source_row_bytes(src) + 16);
  rs->rowbuf = stp_zalloc((size_t) rs->win * rs->channels * 2 + 16);
  /* Eight taps span at most ceil(8/ry)+1 source rows. */
  rs->cache_rows = 2;
  if (rs->ymode == RS_65)
    rs->cache_rows = 8 / rs->ry + 3;
  else if (rs->ymode == RS_MITCHELL)
    rs->cache_rows = 4;
  else if (rs->ymode == RS_LANCZOS)
    rs->cache_rows = 8;
  rs->cache_idx = stp_zalloc(sizeof(int) * rs->cache_rows);
  rs->cache = stp_zalloc(sizeof(unsigned short *) * rs->cache_rows);
  for (int i = 0; i < rs->cache_rows; i++)
    {
      rs->cache_idx[i] = -1;
      rs->cache[i] = stp_zalloc((size_t) rs->wout * rs->channels * 2 + 16);
    }
  rs->out = *src;
  if (keep_depth && rs->src_bps == 1)
    rs->output_row = stp_zalloc((size_t)rs->wout * rs->channels * sizeof(*rs->output_row));
  if (!keep_depth)
    rs->out.type = promoted_type(src->type);
  rs->out.width = rs->wout;
  rs->out.height = rs->hout;
  rs->out.get_row = out_get_row;
  rs->out.ctx = rs;
  if (rs->xmode == RS_LANCZOS || rs->ymode == RS_LANCZOS)
    prepare_lanczos(rs);
  return rs;
}

static tirage_resampler_t *
new_grid(const tirage_source_t *src, int width, int height,
                             tirage_resample_method_t method, char *err, size_t errlen)
{
  const size_t row_limit = 8u * 1024u * 1024u;
  int channels = src ? tirage_source_channels(src) : 0;
  rs_mode_t mode;
  switch (method)
    {
    case TIRAGE_RESAMPLE_NEAREST: mode = RS_NEAREST; break;
    case TIRAGE_RESAMPLE_BILINEAR: mode = RS_LINEAR; break;
    case TIRAGE_RESAMPLE_MITCHELL: mode = RS_MITCHELL; break;
    case TIRAGE_RESAMPLE_LANCZOS3:
    case TIRAGE_RESAMPLE_AUTO: mode = RS_LANCZOS; break;
    default: ERR("unknown resampling method"); return NULL;
    }
  if (!src || !src->get_row || src->width <= 0 || src->height <= 0 ||
      channels <= 0 || width <= 0 || height <= 0 ||
      (size_t) src->width > row_limit / (2u * channels) ||
      (size_t) width > row_limit / (2u * channels))
    {
      ERR("invalid resampling dimensions or row exceeds 8 MiB");
      return NULL;
    }
  tirage_resampler_t *rs = stp_zalloc(sizeof(*rs));
  rs->src = src;
  rs->channels = channels;
  rs->src_bps = tirage_source_row_bytes(src) / ((size_t) src->width * channels);
  rs->win = src->width;
  rs->hin = src->height;
  rs->wout = width;
  rs->hout = height;
  /* An unchanged axis must preserve the original samples even with a cubic
     filter, since Mitchell-Netravali is not interpolating at integer centers. */
  rs->xmode = width == src->width || (method == TIRAGE_RESAMPLE_AUTO && width % src->width == 0) ? RS_NEAREST : mode;
  rs->ymode = height == src->height || (method == TIRAGE_RESAMPLE_AUTO && height % src->height == 0) ? RS_NEAREST : mode;
  return rs;
}

tirage_resampler_t *
tirage_resampler_create_grid(const tirage_source_t *src, int width, int height,
                             tirage_resample_method_t method, char *err, size_t errlen)
{
  tirage_resampler_t *rs = new_grid(src, width, height, method, err, errlen);
  return rs ? init_output(rs, 1) : NULL;
}

static int
lanczos65_factor(int pixels, double points, int dpi, int max_intermediate)
{
  if (dpi != 2400)
    return 0;
  double ppi = pixels * 72.0 / points;
  int pitch = (int)fmin(2881, round(ppi));
  if (pitch < 1 || pitch > 2880 || fabs(ppi - pitch) > 0.0001 || 2880 % pitch || 2400 % pitch == 0)
    return 0;
  int factor = 2880 / pitch;
  return pixels <= max_intermediate / factor ? factor : 0;
}

tirage_resampler_t *
tirage_resampler_create_for_print(const tirage_source_t *src, double width_pt, double height_pt,
                                  int xdpi, int ydpi, tirage_resample_method_t method,
                                  char *err, size_t errlen)
{
  double width = round(width_pt * xdpi / 72.0);
  double height = round(height_pt * ydpi / 72.0);
  if (!isfinite(width) || !isfinite(height) || width_pt <= 0 || height_pt <= 0 ||
      xdpi <= 0 || ydpi <= 0 || width > INT_MAX || height > INT_MAX)
    {
      ERR("invalid print resolution or resampled image dimensions");
      return NULL;
    }
  tirage_resampler_t *rs = new_grid(src, (int)fmax(1, width), (int)fmax(1, height), method, err, errlen);
  if (!rs)
    return NULL;

  if (method == TIRAGE_RESAMPLE_AUTO || method == TIRAGE_RESAMPLE_LANCZOS3)
    {
      int row_limit = (8 * 1024 * 1024) / (2 * rs->channels);
      int rx = lanczos65_factor(rs->win, width_pt, xdpi, row_limit);
      int ry = lanczos65_factor(rs->hin, height_pt, ydpi, INT_MAX);
      if (rx)
        {
          rs->xmode = RS_65;
          rs->rx = rx;
          rs->wmid = rs->win * rx;
          rs->wout = (int)(((int64_t)rs->wmid * 5 + 5) / 6);
        }
      if (ry)
        {
          rs->ymode = RS_65;
          rs->ry = ry;
          rs->hmid = rs->hin * ry;
          rs->hout = (int)(((int64_t)rs->hmid * 5 + 5) / 6);
        }
    }
  return init_output(rs, 1);
}

tirage_resampler_t *
tirage_resampler_create(const tirage_source_t *src, int src_xppi, int src_yppi,
			int out_xppi, int out_yppi, char *err, size_t errlen)
{
  tirage_resampler_t *rs;
  if (!src || src->width <= 0 || src->height <= 0 || src_xppi <= 0 || src_yppi <= 0 || out_xppi <= 0 || out_yppi <= 0)
    {
      ERR("no source");
      return NULL;
    }
  if (tirage_resample_length(1, src_xppi, out_xppi) < 0 ||
      tirage_resample_length(1, src_yppi, out_yppi) < 0)
    {
      ERR("unsupported resampling %dx%d ppi -> %dx%d ppi (need an integer factor, or 360/720/1440 -> 2400)",
	  src_xppi, src_yppi, out_xppi, out_yppi);
      return NULL;
    }
  rs = stp_zalloc(sizeof(tirage_resampler_t));
  rs->src = src;
  rs->channels = tirage_source_channels(src);
  rs->src_bps = tirage_source_row_bytes(src) / ((size_t) src->width * rs->channels);
  rs->win = src->width;
  rs->hin = src->height;
  if (out_xppi % src_xppi == 0)
    {
      rs->xmode = RS_REPLICATE;
      rs->rx = out_xppi / src_xppi;
      rs->wmid = rs->win * rs->rx;
    }
  else
    {
      rs->xmode = RS_65;
      rs->rx = 2880 / src_xppi;
      rs->wmid = rs->win * rs->rx;
    }
  rs->wout = tirage_resample_length(rs->win, src_xppi, out_xppi);
  if (out_yppi % src_yppi == 0)
    {
      rs->ymode = RS_REPLICATE;
      rs->ry = out_yppi / src_yppi;
      rs->hmid = rs->hin * rs->ry;
    }
  else
    {
      rs->ymode = RS_65;
      rs->ry = 2880 / src_yppi;
      rs->hmid = rs->hin * rs->ry;
    }
  rs->hout = tirage_resample_length(rs->hin, src_yppi, out_yppi);
  return init_output(rs, 0);
}

int
tirage_resampler_lanczos65_axes(const tirage_resampler_t *rs)
{
  return rs ? (rs->xmode == RS_65) + 2 * (rs->ymode == RS_65) : 0;
}

const tirage_source_t *
tirage_resampler_source(tirage_resampler_t *rs)
{
  return rs ? &rs->out : NULL;
}

void
tirage_resampler_free(tirage_resampler_t *rs)
{
  int i;
  if (!rs)
    return;
  for (i = 0; i < rs->cache_rows; i++)
    stp_free(rs->cache[i]);
  stp_free(rs->cache);
  stp_free(rs->cache_idx);
  stp_free(rs->srcrow);
  stp_free(rs->rowbuf);
  stp_free(rs->output_row);
  stp_free(rs->lanczos_accum);
  stp_free(rs->lanczos_weights);
  stp_free(rs->lanczos_spans);
  stp_free(rs->lanczos_kernel);
  stp_free(rs);
}
