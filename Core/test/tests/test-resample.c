/* test-resample.c — 6:5 Lanczos-3 decimation and the resampling wrapper. */
#include <tirage/tirage-resample.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

static int failures = 0;
static const unsigned char *g8_ptr;

static int
gray_row(void *c, int r, unsigned char *b, size_t n)
{
  (void) c; (void) r;
  memcpy(b, g8_ptr, n);
  return n == 6 ? 0 : -1;
}
#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); failures++; } } while (0)

typedef struct { int w, h, ch; unsigned short *px; } img_t;

static int
img_row(void *ctx, int row, unsigned char *buf, size_t bytes)
{
  img_t *im = ctx;
  if (bytes != (size_t) im->w * im->ch * 2)
    return -1;
  memcpy(buf, im->px + (size_t) row * im->w * im->ch, bytes);
  return 0;
}

int
main(void)
{
  unsigned short in[600], out[500];
  int i;
  char err[128];

  /* 1. constant reproduces exactly */
  for (i = 0; i < 600; i++) in[i] = 65535;
  tirage_rs65_row(in, 600, 1, out, 500, 1);
  for (i = 0; i < 500; i++) if (out[i] != 65535) { CHECK(0, "constant 65535 not preserved"); break; }
  for (i = 0; i < 600; i++) in[i] = 12345;
  tirage_rs65_row(in, 600, 1, out, 500, 1);
  for (i = 0; i < 500; i++) if (out[i] != 12345) { CHECK(0, "constant 12345 not preserved"); break; }

  /* 2. linear ramp preserved to +-1 LSB away from the edges */
  for (i = 0; i < 600; i++) in[i] = (unsigned short) (i * 100);
  tirage_rs65_row(in, 600, 1, out, 500, 1);
  {
    int bad = 0;
    for (i = 10; i < 490; i++)
      {
	double c = 1.2 * i + 0.1;         /* centre on the 2880 grid */
	double expect = c * 100.0;
	if (fabs(out[i] - expect) > 1.5)
	  bad++;
      }
    CHECK(bad == 0, "ramp preserved within 1 LSB");
  }

  /* 3. impulse response reproduces the Q14 table (phase 2, symmetric) */
  memset(in, 0, sizeof in);
  in[300] = 16384;                        /* 2880-grid sample 300 = base of output 250 (phase 0) */
  tirage_rs65_row(in, 600, 1, out, 500, 1);
  {
    /* output n=250: base=300, phase 0, tap k=3 (offset 0) -> 13512 */
    CHECK(out[250] == 13512, "impulse: phase-0 centre tap 13512");
    /* output n=251: base=301, phase 1, tap offset -1 (k=2) -> -832 -> clamps to 0 */
    CHECK(out[251] == 0, "impulse: negative lobe clamps to 0");
    /* output n=249: base=298, phase 4, tap offset +2 (k=5) -> 1050 */
    CHECK(out[249] == 1050, "impulse: phase-4 tap +2 = 1050");
  }

  /* 4. size accounting: 5 out per 6 in; awkward sizes round up */
  CHECK(tirage_resample_length(600, 720, 2400) == 2000, "720 ppi 600 px -> 2000 px at 2400");
  CHECK(tirage_resample_length(601, 720, 2400) == 2004, "601 px -> ceil(2404*5/6)=2004");
  CHECK(tirage_resample_length(100, 600, 2400) == 400, "600 ppi integer path");
  CHECK(tirage_resample_length(100, 500, 2400) == -1, "unsupported pitch rejected");

  /* 5. wrapper: 720 ppi 8-bit gray, 2 rows x 12 px -> 2400 grid, edges without fringe, 2 channels stride */
  {
    img_t im;
    tirage_source_t src;
    tirage_resampler_t *rs;
    const tirage_source_t *o;
    unsigned short row[4096];
    int x;
    im.w = 12; im.h = 3; im.ch = 2;
    im.px = malloc((size_t) im.w * im.h * im.ch * 2);
    for (i = 0; i < im.w * im.h; i++) { im.px[2 * i] = 40000; im.px[2 * i + 1] = 1000; }
    memset(&src, 0, sizeof src);
    src.type = TIRAGE_SRC_CMYK16;   /* any 2-byte type works for the test; channels via a 2-channel hack is not possible */
    src.width = im.w; src.height = im.h; src.get_row = img_row; src.ctx = &im;
    /* use RAW16 with 2 channels to exercise the stride */
    src.type = TIRAGE_SRC_RAW16; src.channels = 2;
    rs = tirage_resampler_create(&src, 720, 720, 2400, 2400, err, sizeof err);
    CHECK(rs != NULL, "wrapper creates for 720 -> 2400");
    if (rs)
      {
	o = tirage_resampler_source(rs);
	CHECK(o->width == 40 && o->height == 10 && o->channels == 2, "wrapper size 12x3 -> 40x10");
	CHECK(o->get_row(o->ctx, 0, (unsigned char *) row, (size_t) o->width * 2 * 2) == 0, "row 0 reads");
	for (x = 0; x < o->width; x++)
	  if (row[2 * x] != 40000 || row[2 * x + 1] != 1000) { CHECK(0, "constant 2-channel image preserved incl. edges"); break; }
	CHECK(o->get_row(o->ctx, 9, (unsigned char *) row, (size_t) o->width * 2 * 2) == 0, "last row reads");
	for (x = 0; x < o->width; x++)
	  if (row[2 * x] != 40000 || row[2 * x + 1] != 1000) { CHECK(0, "constant preserved on the last row"); break; }
	tirage_resampler_free(rs);
      }
    /* integer path: 600 ppi -> 2400 replicates 4x */
    src.type = TIRAGE_SRC_RAW16; src.channels = 2;
    rs = tirage_resampler_create(&src, 600, 600, 2400, 2400, err, sizeof err);
    CHECK(rs && tirage_resampler_source(rs)->width == 48 && tirage_resampler_source(rs)->height == 12, "600 -> 2400 replicates 4x");
    if (rs) tirage_resampler_free(rs);
    free(im.px);
  }
  /* 6. 8-bit sources are promoted to 16-bit */
  {
    unsigned char g8[6] = { 0, 128, 255, 255, 128, 0 };
    tirage_source_t src;
    tirage_resampler_t *rs;
    unsigned short row[64];
    g8_ptr = g8;
    memset(&src, 0, sizeof src);
    src.type = TIRAGE_SRC_GRAY8; src.width = 6; src.height = 1; src.get_row = gray_row; src.ctx = NULL;
    rs = tirage_resampler_create(&src, 300, 300, 2400, 2400, err, sizeof err);
    CHECK(rs && tirage_resampler_source(rs)->type == TIRAGE_SRC_GRAY16 && tirage_resampler_source(rs)->width == 48, "gray8 promoted, 8x");
    if (rs)
      {
	const tirage_source_t *o = tirage_resampler_source(rs);
	CHECK(o->get_row(o->ctx, 0, (unsigned char *) row, 48 * 2) == 0 && row[0] == 0 && row[8] == 128 * 257 && row[16] == 65535, "8-bit values scaled by 257 and replicated");
	tirage_resampler_free(rs);
      }
  }
  /* Explicit grid methods preserve bit depth and can use noninteger ratios. */
  {
    unsigned short pixels[] = {10000, 20000, 30000, 40000};
    img_t image = {2, 2, 1, pixels};
    tirage_source_t source = {0};
    source.type = TIRAGE_SRC_GRAY16;
    source.width = source.height = 2;
    source.ctx = &image;
    source.get_row = img_row;
    unsigned short nearest[5], bilinear[5], mitchell[5];
    tirage_resample_method_t methods[] = {
      TIRAGE_RESAMPLE_NEAREST, TIRAGE_RESAMPLE_BILINEAR, TIRAGE_RESAMPLE_MITCHELL
    };
    unsigned short *rows[] = {nearest, bilinear, mitchell};
    for (int method = 0; method < 3; method++)
      {
        tirage_resampler_t *rs = tirage_resampler_create_grid(&source, 5, 3, methods[method], err, sizeof err);
        CHECK(rs != NULL, "grid resampler accepts noninteger ratios");
        if (!rs)
          return 1;
        const tirage_source_t *out = tirage_resampler_source(rs);
        CHECK(out->width == 5 && out->height == 3 && out->type == TIRAGE_SRC_GRAY16, "grid size and depth");
        CHECK(out->get_row(out->ctx, 2, (unsigned char *)rows[method], sizeof(nearest)) == 0, "last grid row");
        CHECK(out->get_row(out->ctx, 1, (unsigned char *)rows[method], sizeof(nearest)) == 0, "grid row after seeking back");
        tirage_resampler_free(rs);
      }
    CHECK(nearest[2] == 40000 && bilinear[2] == 25000 && mitchell[2] == 25000, "grid sampling at image center");
    CHECK(mitchell[0] != bilinear[0] && mitchell[1] != bilinear[1], "Mitchell uses a different filter from bilinear");
  }
  {
    static const unsigned char pixels[] = {0, 40, 100, 160, 220, 255};
    g8_ptr = pixels;
    tirage_source_t source = {0};
    source.type = TIRAGE_SRC_GRAY8;
    source.width = 6;
    source.height = 1;
    source.get_row = gray_row;
    tirage_resampler_t *rs = tirage_resampler_create_grid(&source, 3, 1, TIRAGE_RESAMPLE_NEAREST, err, sizeof err);
    CHECK(rs != NULL, "8-bit grid resampler");
    if (rs)
      {
        const tirage_source_t *out = tirage_resampler_source(rs);
        unsigned char samples[3];
        CHECK(out->type == TIRAGE_SRC_GRAY8 && out->get_row(out->ctx, 0, samples, sizeof(samples)) == 0 &&
              samples[0] == 40 && samples[1] == 160 && samples[2] == 255, "nearest resampling preserves 8-bit samples");
        tirage_resampler_free(rs);
      }
  }
  {
    unsigned short pixels[96];
    img_t image = {12, 8, 1, pixels};
    tirage_source_t source = {0};
    source.type = TIRAGE_SRC_GRAY16;
    source.width = image.w;
    source.height = image.h;
    source.get_row = img_row;
    source.ctx = &image;
    for (int i = 0; i < 96; i++)
      pixels[i] = 12345;
    tirage_resampler_t *rs = tirage_resampler_create_grid(&source, 7, 5, TIRAGE_RESAMPLE_LANCZOS3, err, sizeof err);
    CHECK(rs != NULL, "Lanczos accepts noninteger downsampling");
    if (rs)
      {
        const tirage_source_t *out = tirage_resampler_source(rs);
        unsigned short row[7];
        for (int y = 0; y < 5; y++)
          {
            CHECK(out->get_row(out->ctx, y, (unsigned char *)row, sizeof row) == 0, "Lanczos row");
            for (int x = 0; x < 7; x++)
              CHECK(row[x] == 12345, "Lanczos preserves a constant, including at the edges");
          }
        tirage_resampler_free(rs);
      }

    for (int i = 0; i < 96; i++)
      pixels[i] = ((i / 12 + i % 12) % 2) ? 65535 : 0;
    rs = tirage_resampler_create_grid(&source, 1, 1, TIRAGE_RESAMPLE_LANCZOS3, err, sizeof err);
    CHECK(rs != NULL, "Lanczos handles severe reduction");
    if (rs)
      {
        const tirage_source_t *out = tirage_resampler_source(rs);
        unsigned short pixel;
        CHECK(out->get_row(out->ctx, 0, (unsigned char *)&pixel, sizeof pixel) == 0 &&
              abs((int)pixel - 32768) <= 1, "Lanczos low-pass maps a checkerboard to its mean within one sample");
        tirage_resampler_free(rs);
      }

    rs = tirage_resampler_create_for_print(&source, 1.2, 0.8, 2400, 1200,
                                           TIRAGE_RESAMPLE_AUTO, err, sizeof err);
    CHECK(rs && tirage_resampler_lanczos65_axes(rs) == 1, "auto selects 6:5 only on the 2400 DPI axis");
    if (rs)
      {
        const tirage_source_t *out = tirage_resampler_source(rs);
        unsigned short row[40];
        CHECK(out->width == 40 && out->height == 13, "600-family grid dimensions");
        CHECK(out->get_row(out->ctx, 0, (unsigned char *)row, sizeof row) == 0, "mixed fixed and generic Lanczos");
        tirage_resampler_free(rs);
      }
    rs = tirage_resampler_create_for_print(&source, 1.3, 0.9, 2400, 1200,
                                           TIRAGE_RESAMPLE_LANCZOS3, err, sizeof err);
    CHECK(rs && tirage_resampler_lanczos65_axes(rs) == 0, "incompatible effective PPI uses general Lanczos");
    tirage_resampler_free(rs);
    rs = tirage_resampler_create_for_print(&source, 1.2, 0.8, 2880, 1440,
                                           TIRAGE_RESAMPLE_LANCZOS3, err, sizeof err);
    CHECK(rs && tirage_resampler_lanczos65_axes(rs) == 0, "2880 DPI modes use general Lanczos");
    tirage_resampler_free(rs);
  }
  printf("test-resample: %d failures\n", failures);
  return failures ? 1 : 0;
}
