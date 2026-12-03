/*
 * tirage-resample.c — 6:5 Lanczos-3 decimation and integer replication as a
 * tirage_source_t wrapper. See docs and OpenRIP_600family_handoff.md §4.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <tirage/tirage-resample.h>
#include <stdlib.h>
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

typedef enum { RS_REPLICATE, RS_65 } rs_mode_t;

struct tirage_resampler
{
  const tirage_source_t *src;
  tirage_source_t out;
  int channels;
  int src_bps;                 /* bytes per sample of the source: 1 or 2 */
  rs_mode_t xmode, ymode;
  int rx, ry;                  /* replication factors to the intermediate grid */
  int win, wmid, wout;         /* source width, intermediate (2880) width, output width */
  int hin, hmid, hout;
  unsigned char *srcrow;       /* one source row as read */
  unsigned short *rowbuf;      /* source row promoted to 16-bit (win*channels) */
  /* horizontally processed rows cached by source row index */
  int cache_rows;
  int *cache_idx;
  unsigned short **cache;      /* each wout*channels (or win*channels*rx when RS_REPLICATE) */
  int next_src_row;            /* rows are consumed in order */
  unsigned short *acc[8];      /* per-tap row pointers (vertical 6:5) */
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
  /* replicate to the 2880 grid then 6:5, per channel with strides */
  {
    unsigned short *mid = malloc((size_t) rs->wmid * 2);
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
  int i, slot = -1, oldest = 0;
  if (src_row < 0)
    src_row = 0;
  if (src_row >= rs->hin)
    src_row = rs->hin - 1;
  for (i = 0; i < rs->cache_rows; i++)
    if (rs->cache_idx[i] == src_row)
      return rs->cache[i];
  /* evict the smallest index (rows are consumed in increasing order) */
  for (i = 0; i < rs->cache_rows; i++)
    if (rs->cache_idx[i] < 0)
      {
	slot = i;
	break;
      }
  if (slot < 0)
    {
      for (i = 1; i < rs->cache_rows; i++)
	if (rs->cache_idx[i] < rs->cache_idx[oldest])
	  oldest = i;
      slot = oldest;
    }
  if (hprocess(rs, src_row, rs->cache[slot]) < 0)
    return NULL;
  rs->cache_idx[slot] = src_row;
  return rs->cache[slot];
}

static int
out_get_row(void *ctx, int row, unsigned char *buf, size_t bytes)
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

tirage_resampler_t *
tirage_resampler_create(const tirage_source_t *src, int src_xppi, int src_yppi,
			int out_xppi, int out_yppi, char *err, size_t errlen)
{
  tirage_resampler_t *rs;
  int i;
  if (!src || src->width <= 0 || src->height <= 0)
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
  rs->srcrow = stp_zalloc(tirage_source_row_bytes(src) + 16);
  rs->rowbuf = stp_zalloc((size_t) rs->win * rs->channels * 2 + 16);
  /* 8 taps span at most ceil(8/ry)+1 source rows; keep a little slack */
  rs->cache_rows = (rs->ymode == RS_65 ? 8 / (rs->ry > 0 ? rs->ry : 1) + 3 : 2);
  rs->cache_idx = stp_zalloc(sizeof(int) * rs->cache_rows);
  rs->cache = stp_zalloc(sizeof(unsigned short *) * rs->cache_rows);
  for (i = 0; i < rs->cache_rows; i++)
    {
      rs->cache_idx[i] = -1;
      rs->cache[i] = stp_zalloc((size_t) rs->wout * rs->channels * 2 + 16);
    }
  rs->out = *src;
  rs->out.type = promoted_type(src->type);
  rs->out.width = rs->wout;
  rs->out.height = rs->hout;
  rs->out.get_row = out_get_row;
  rs->out.ctx = rs;
  return rs;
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
  stp_free(rs);
}
