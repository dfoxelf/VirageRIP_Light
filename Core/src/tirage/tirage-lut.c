/*
 * tirage-lut.c — build and apply per-(input, slot) lookup tables.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <tirage/tirage-lut.h>
#include <stdlib.h>
#include <string.h>

#define ERR(...) do { if (err && errlen) snprintf(err, errlen, __VA_ARGS__); } while (0)
#define LUT_SIZE 65536

static unsigned short *
table_from_curve(const stp_curve_t *curve)
{
  stp_curve_t *c = stp_curve_create_copy(curve);
  const unsigned short *d;
  size_t n;
  unsigned short *t;
  if (!c)
    return NULL;
  if (!stp_curve_resample(c, LUT_SIZE))
    {
      stp_curve_destroy(c);
      return NULL;
    }
  d = stp_curve_get_ushort_data(c, &n);
  if (!d || n != LUT_SIZE)
    {
      stp_curve_destroy(c);
      return NULL;
    }
  t = stp_malloc(LUT_SIZE * sizeof(unsigned short));
  memcpy(t, d, LUT_SIZE * sizeof(unsigned short));
  stp_curve_destroy(c);
  return t;
}

tirage_lut_t *
tirage_lut_build(const tirage_curveset_t *cs, const tirage_head_t *head,
		 const char *const *input_order, int n_inputs,
		 char *err, size_t errlen)
{
  tirage_lut_t *lut;
  int i, s;
  if (!cs || !head)
    {
      ERR("no curve set or head");
      return NULL;
    }
  if (!input_order)
    n_inputs = cs->n_inputs;
  if (n_inputs <= 0 || n_inputs > TIRAGE_MAX_INPUTS || head->channels > TIRAGE_MAX_SLOTS)
    {
      ERR("bad input or slot count");
      return NULL;
    }
  lut = stp_zalloc(sizeof(tirage_lut_t));
  lut->n_inputs = n_inputs;
  lut->n_slots = head->channels;
  for (s = 0; s < lut->n_slots; s++)
    lut->darkness[s] = 1.0;
  for (i = 0; i < n_inputs; i++)
    {
      const char *iname = input_order ? input_order[i] : cs->inputs[i].name;
      const tirage_input_t *in = tirage_curveset_find_input(cs, iname);
      int j;
      if (!in)
	{
	  ERR("curve set has no input named %s", iname);
	  tirage_lut_free(lut);
	  return NULL;
	}
      lut->input_names[i] = stp_strdup(iname);
      for (j = 0; j < in->n_slots; j++)
	{
	  int idx = tirage_head_slot_index(head, in->slots[j].name);
	  if (idx < 0)
	    {
	      ERR("input %s: slot %s is not on this head", iname, in->slots[j].name);
	      tirage_lut_free(lut);
	      return NULL;
	    }
	  lut->table[i][idx] = table_from_curve(in->slots[j].curve);
	  if (!lut->table[i][idx])
	    {
	      ERR("input %s slot %s: could not resample curve", iname, in->slots[j].name);
	      tirage_lut_free(lut);
	      return NULL;
	    }
	  lut->darkness[idx] = in->slots[j].darkness;
	  {
	    const tirage_channel_t *ch = tirage_curveset_find_channel(cs, in->slots[j].name);
	    if (ch)
	      lut->darkness[idx] = ch->darkness;
	  }
	}
    }
  lut->darkness_known = cs->darkness_known;
  return lut;
}

tirage_lut_t *
tirage_lut_identity(const tirage_head_t *head, int slot_index)
{
  tirage_lut_t *lut;
  int s;
  if (!head || head->channels > TIRAGE_MAX_SLOTS || slot_index >= head->channels)
    return NULL;
  lut = stp_zalloc(sizeof(tirage_lut_t));
  lut->n_inputs = 1;
  lut->n_slots = head->channels;
  lut->input_names[0] = stp_strdup("Gray");
  for (s = 0; s < lut->n_slots; s++)
    lut->darkness[s] = 1.0;
  if (slot_index >= 0)
    {
      unsigned short *t = stp_malloc(LUT_SIZE * sizeof(unsigned short));
      unsigned k;
      for (k = 0; k < LUT_SIZE; k++)
	t[k] = (unsigned short) k;
      lut->table[0][slot_index] = t;
    }
  return lut;
}

void
tirage_lut_free(tirage_lut_t *lut)
{
  int i, s;
  if (!lut)
    return;
  for (i = 0; i < TIRAGE_MAX_INPUTS; i++)
    {
      stp_free(lut->input_names[i]);
      for (s = 0; s < TIRAGE_MAX_SLOTS; s++)
	stp_free(lut->table[i][s]);
    }
  stp_free(lut);
}

int
tirage_lut_input_index(const tirage_lut_t *lut, const char *name)
{
  int i;
  for (i = 0; lut && name && i < lut->n_inputs; i++)
    if (lut->input_names[i] && strcmp(lut->input_names[i], name) == 0)
      return i;
  return -1;
}

void
tirage_lut_apply(const tirage_lut_t *lut, const unsigned short *demand,
		 unsigned short *out, int width)
{
  const int ni = lut->n_inputs, ns = lut->n_slots;
  int x, i, s;
  /* A row with no demand anywhere (paper white across the sheet, the
     common case on a large page) gets the LUT's output for zero demand
     once per slot instead of once per pixel. */
  {
    const size_t n = (size_t) width * ni;
    size_t k;
    for (k = 0; k < n && !demand[k]; k++)
      ;
    if (k == n)
      {
	unsigned short white[TIRAGE_MAX_SLOTS];
	for (s = 0; s < ns; s++)
	  {
	    unsigned acc = 0;
	    for (i = 0; i < ni; i++)
	      if (lut->table[i][s])
		acc += lut->table[i][s][0];
	    white[s] = acc > 65535 ? 65535 : (unsigned short) acc;
	  }
	for (x = 0; x < width; x++)
	  memcpy(out + (size_t) x * ns, white, (size_t) ns * sizeof white[0]);
	return;
      }
  }
  for (x = 0; x < width; x++)
    {
      const unsigned short *d = demand + (size_t) x * ni;
      unsigned short *o = out + (size_t) x * ns;
      for (s = 0; s < ns; s++)
	{
	  unsigned acc = 0;
	  for (i = 0; i < ni; i++)
	    {
	      const unsigned short *t = lut->table[i][s];
	      if (t)
		acc += t[d[i]];
	    }
	  o[s] = acc > 65535 ? 65535 : (unsigned short) acc;
	}
    }
}

void
tirage_demand_from_gray16(const unsigned short *g, unsigned short *demand, int width)
{
  int x;
  for (x = 0; x < width; x++)
    demand[x] = (unsigned short) (65535 - g[x]);
}

void
tirage_demand_from_gray8(const unsigned char *g, unsigned short *demand, int width)
{
  int x;
  for (x = 0; x < width; x++)
    demand[x] = (unsigned short) (65535 - g[x] * 257);
}

void
tirage_demand_from_rgb16(const unsigned short *rgb, unsigned short *demand, int width,
			 unsigned long *nonneutral)
{
  int x;
  unsigned long nn = 0;
  for (x = 0; x < width; x++)
    {
      int r = rgb[3 * x], gg = rgb[3 * x + 1], b = rgb[3 * x + 2];
      if (abs(r - gg) > 514 || abs(b - gg) > 514)
	nn++;
      demand[x] = (unsigned short) (65535 - gg);
    }
  if (nonneutral)
    *nonneutral += nn;
}

void
tirage_demand_from_rgb8(const unsigned char *rgb, unsigned short *demand, int width,
			unsigned long *nonneutral)
{
  int x;
  unsigned long nn = 0;
  for (x = 0; x < width; x++)
    {
      int r = rgb[3 * x], gg = rgb[3 * x + 1], b = rgb[3 * x + 2];
      if (abs(r - gg) > 2 || abs(b - gg) > 2)
	nn++;
      demand[x] = (unsigned short) (65535 - gg * 257);
    }
  if (nonneutral)
    *nonneutral += nn;
}

void
tirage_demand_from_k16(const unsigned short *k, unsigned short *demand, int width)
{
  memcpy(demand, k, (size_t) width * sizeof(unsigned short));
}

void
tirage_demand_from_k8(const unsigned char *k, unsigned short *demand, int width)
{
  int x;
  for (x = 0; x < width; x++)
    demand[x] = (unsigned short) (k[x] * 257);
}

void
tirage_demand_from_cmyk16(const unsigned short *cmyk, unsigned short *demand, int width,
			  int kcmy_order)
{
  int x;
  for (x = 0; x < width; x++)
    {
      const unsigned short *p = cmyk + 4 * x;
      unsigned short *d = demand + 4 * x;
      if (kcmy_order)
	{
	  d[0] = p[1]; d[1] = p[2]; d[2] = p[3]; d[3] = p[0];
	}
      else
	{
	  d[0] = p[0]; d[1] = p[1]; d[2] = p[2]; d[3] = p[3];
	}
    }
}

void
tirage_demand_from_cmyk8(const unsigned char *cmyk, unsigned short *demand, int width,
			 int kcmy_order)
{
  int x;
  for (x = 0; x < width; x++)
    {
      const unsigned char *p = cmyk + 4 * x;
      unsigned short *d = demand + 4 * x;
      if (kcmy_order)
	{
	  d[0] = p[1] * 257; d[1] = p[2] * 257; d[2] = p[3] * 257; d[3] = p[0] * 257;
	}
      else
	{
	  d[0] = p[0] * 257; d[1] = p[1] * 257; d[2] = p[2] * 257; d[3] = p[3] * 257;
	}
    }
}

/* ---- QuadToneRIP ink-separation chart decoding ------------------------- */

int
tirage_calimage_ink(unsigned r8, unsigned b8)
{
  unsigned sel = (~r8) & 0xffu;
  int base = 0, bit;
  if (!sel)
    {
      sel = (~b8) & 0xffu;
      base = 8;
      if (!sel)
	return -1;
    }
  /* Most significant zero bit wins if a pixel names more than one ink. */
  for (bit = 7; bit >= 0; bit--)
    if (sel & (1u << bit))
      break;
  return base + (7 - bit);
}

static inline void
calimage_pixel(int ink, unsigned amount16, const int *slot_of_ink, int n_inks,
	       int channels, unsigned short *out, unsigned long *unmapped)
{
  int c;
  for (c = 0; c < channels; c++)
    out[c] = 0;
  if (ink < 0 || amount16 == 0)
    return;
  if (ink >= n_inks || slot_of_ink[ink] < 0 || slot_of_ink[ink] >= channels)
    {
      if (unmapped)
	(*unmapped)++;
      return;
    }
  out[slot_of_ink[ink]] = (unsigned short) amount16;
}

void
tirage_calimage_row8(const unsigned char *rgb, int w, const int *slot_of_ink, int n_inks,
		     int channels, unsigned short *out, unsigned long *unmapped)
{
  int x;
  for (x = 0; x < w; x++, rgb += 3, out += channels)
    calimage_pixel(tirage_calimage_ink(rgb[0], rgb[2]), (255u - rgb[1]) * 257u,
		   slot_of_ink, n_inks, channels, out, unmapped);
}

void
tirage_calimage_row16(const unsigned short *rgb, int w, const int *slot_of_ink, int n_inks,
		      int channels, unsigned short *out, unsigned long *unmapped)
{
  int x;
  for (x = 0; x < w; x++, rgb += 3, out += channels)
    {
      /* Ink selection reads the 8-bit value (rounded), so a 16-bit chart or a
         ColorSync-rounded 8-bit one still names the right ink. */
      unsigned r8 = (rgb[0] + 128u) / 257u, b8 = (rgb[2] + 128u) / 257u;
      calimage_pixel(tirage_calimage_ink(r8, b8), 65535u - rgb[1],
		     slot_of_ink, n_inks, channels, out, unmapped);
    }
}
