/*
 * test-calimage.c — QuadToneRIP ink-separation chart decoding and the QTR
 * channel order derived from the head registry.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <tirage/tirage.h>
#include <stdio.h>
#include <string.h>

static int fails = 0;
#define CHECK(cond, ...) do { if (!(cond)) { fails++; fprintf(stderr, "FAIL %s:%d: ", __FILE__, __LINE__); \
  fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); } } while (0)

static void
check_order(const char *driver, int channels, const char *expect)
{
  const tirage_head_t *h = tirage_head_find(driver, channels);
  char buf[128];
  if (!h)
    {
      fprintf(stderr, "note: no head %s/%d in the registry, order check skipped\n", driver, channels);
      return;
    }
  tirage_head_qtr_order_string(h, buf, sizeof buf, " ");
  CHECK(strcmp(buf, expect) == 0, "%s/%d order \"%s\", expected \"%s\"", driver, channels, buf, expect);
}

int
main(void)
{
  /* Ink numbers from the red/blue one-cold masks (values measured in
     QTR's CurveDesign/Images/inkseparation8.tif and inkseparation10.tif). */
  static const int red[8] = { 127, 191, 223, 239, 247, 251, 253, 254 };
  int i;
  for (i = 0; i < 8; i++)
    {
      CHECK(tirage_calimage_ink(red[i], 255) == i, "R=%d B=255 -> %d, expected %d", red[i], tirage_calimage_ink(red[i], 255), i);
      CHECK(tirage_calimage_ink(255, red[i]) == 8 + i, "R=255 B=%d -> %d, expected %d", red[i], tirage_calimage_ink(255, red[i]), 8 + i);
    }
  CHECK(tirage_calimage_ink(255, 255) == -1, "white must name no ink");
  CHECK(tirage_calimage_ink(0, 255) == 0, "R=0 (every bit cold) resolves to ink 0");
  CHECK(tirage_calimage_ink(127, 127) == 0, "red wins over blue");

  /* Row decoding, 8-bit: a synthetic head whose chart ink i lives in raw slot map[i]. */
  {
    static const int map[8] = { 3, 0, 5, 7, 4, 6, 1, 2 };
    unsigned char rgb[5 * 3] = { 127, 255, 255,   /* ink 0, no amount */
				 127, 0, 255,     /* ink 0 full -> slot 3 */
				 223, 128, 255,   /* ink 2 half -> slot 5 */
				 255, 0, 191,     /* ink 9: not on this head */
				 255, 255, 255 }; /* white */
    unsigned short out[5 * 8];
    unsigned long unmapped = 0;
    int x, c;
    memset(out, 0xee, sizeof out);
    tirage_calimage_row8(rgb, 5, map, 8, 8, out, &unmapped);
    for (x = 0; x < 5; x++)
      for (c = 0; c < 8; c++)
	{
	  unsigned expect = 0;
	  if (x == 1 && c == 3) expect = 65535;
	  if (x == 2 && c == 5) expect = 127 * 257;
	  CHECK(out[x * 8 + c] == expect, "px %d slot %d = %u, expected %u", x, c, out[x * 8 + c], expect);
	}
    CHECK(unmapped == 1, "unmapped %lu, expected 1", unmapped);
  }
  /* 16-bit: selection is by the rounded 8-bit value, amount keeps 16 bits. */
  {
    static const int map[8] = { 0, 1, 2, 3, 4, 5, 6, 7 };
    unsigned short rgb[3 * 3] = { 254 * 257, 1000, 65535,        /* ink 7, amount 64535 */
				  254 * 257 - 100, 0, 65535,     /* still 254 -> ink 7 */
				  65535, 65535, 191 * 257 + 60 };/* ink 9 -> unmapped, amount 0 anyway */
    unsigned short out[3 * 8];
    unsigned long unmapped = 0;
    tirage_calimage_row16(rgb, 3, map, 8, 8, out, &unmapped);
    CHECK(out[7] == 64535, "16-bit amount %u, expected 64535", out[7]);
    CHECK(out[8 + 7] == 65535, "rounded selection: slot 7 = %u", out[8 + 7]);
    CHECK(out[16 + 0] == 0 && out[16 + 7] == 0, "zero amount prints nothing");
    CHECK(unmapped == 0, "zero-amount pixels are not counted as unmapped (%lu)", unmapped);
  }
  /* Registry-derived QTR chart order (the .quad header order QTR uses). */
  check_order("escp2-p800", 8, "K C M Y LC LM LK LLK");
  check_order("escp2-3880", 8, "K C M Y LC LM LK LLK");
  check_order("escp2-9900", 10, "K C M Y LC LM LK LLK OR GR");
  check_order("escp2-p900", 10, "K C M Y LC LM LK LLK V MK");
  check_order("escp2-r1800", 8, "MK C M Y R B PK GL");
  if (fails)
    {
      fprintf(stderr, "test-calimage: %d failure(s)\n", fails);
      return 1;
    }
  puts("test-calimage: ok");
  return 0;
}
