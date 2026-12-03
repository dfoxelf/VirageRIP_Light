/* test-lut.c — LUT application and demand builders. */
#include <tirage/tirage-lut.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures = 0;
#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); failures++; } } while (0)

int
main(void)
{
  const tirage_head_t *head = tirage_head_find("escp2-p800", 8);
  tirage_lut_t *lut;
  unsigned short demand[8], out[64];
  int ib, ilb, x;
  CHECK(head && head->channels == 8, "P800 head");
  ib = tirage_head_slot_index(head, "Black");
  ilb = tirage_head_slot_index(head, "LightBlack");

  /* identity to one slot */
  lut = tirage_lut_identity(head, ilb);
  CHECK(lut && lut->n_inputs == 1 && lut->n_slots == 8, "identity LUT shape");
  demand[0] = 0; demand[1] = 12345; demand[2] = 65535;
  tirage_lut_apply(lut, demand, out, 3);
  CHECK(out[0 * 8 + ilb] == 0 && out[1 * 8 + ilb] == 12345 && out[2 * 8 + ilb] == 65535, "identity routes 1:1");
  for (x = 0; x < 3; x++)
    CHECK(out[x * 8 + ib] == 0 && out[x * 8 + 3] == 0, "identity leaves other slots at 0");
  tirage_lut_free(lut);

  /* no-slot identity: everything zero */
  lut = tirage_lut_identity(head, -1);
  tirage_lut_apply(lut, demand, out, 3);
  for (x = 0; x < 24; x++)
    CHECK(out[x] == 0, "no-slot LUT prints nothing");
  tirage_lut_free(lut);

  /* summing over two inputs with clamp */
  {
    tirage_curveset_t *cs = tirage_curveset_create("Sum", "escp2-p800", 8);
    double full[2] = { 0.0, 65535.0 };
    double half[2] = { 0.0, 40000.0 };
    stp_curve_t *cf = tirage_curve_from_values(full, 2), *ch = tirage_curve_from_values(half, 2);
    tirage_input_t *a = tirage_curveset_add_input(cs, "Cyan");
    tirage_input_t *b = tirage_curveset_add_input(cs, "Black");
    const char *order[2] = { "Cyan", "Black" };
    char err[128];
    CHECK(tirage_input_add_slot(a, "Black", ch, 1.0) == 0, "add slot a");
    CHECK(tirage_input_add_slot(b, "Black", ch, 1.0) == 0, "add slot b");
    CHECK(tirage_input_add_slot(b, "LightBlack", cf, 0.5) == 0, "add slot b2");
    lut = tirage_lut_build(cs, head, order, 2, err, sizeof err);
    CHECK(lut != NULL, "sum LUT builds");
    if (lut)
      {
	unsigned short d2[4] = { 65535, 65535, 32768, 0 };
	tirage_lut_apply(lut, d2, out, 2);
	CHECK(out[ib] == 65535, "two full inputs clamp at 65535 (40000+40000)");
	CHECK(out[ilb] == 65535, "LightBlack from Black input only");
	CHECK(out[8 + ib] > 19000 && out[8 + ib] < 21000, "half Cyan demand gives ~20000 on Black");
	CHECK(out[8 + ilb] == 0, "zero Black demand gives 0 on LightBlack");
	CHECK(lut->darkness[ilb] == 0.5, "darkness from set");
	tirage_lut_free(lut);
      }
    /* requesting a missing input fails */
    {
      const char *bad[1] = { "Gray" };
      CHECK(tirage_lut_build(cs, head, bad, 1, err, sizeof err) == NULL && strstr(err, "Gray"), "missing input reported");
    }
    stp_curve_destroy(cf); stp_curve_destroy(ch);
    tirage_curveset_free(cs);
  }

  /* demand builders */
  {
    unsigned char g8[3] = { 255, 128, 0 };
    unsigned short g16[3] = { 65535, 32768, 0 };
    unsigned char rgb8[9] = { 255, 255, 255,  10, 10, 10,  200, 100, 50 };
    unsigned short d[12];
    unsigned long nn = 0;
    tirage_demand_from_gray8(g8, d, 3);
    CHECK(d[0] == 0 && d[1] == 65535 - 128 * 257 && d[2] == 65535, "gray8 demand = 65535 - v*257");
    tirage_demand_from_gray16(g16, d, 3);
    CHECK(d[0] == 0 && d[1] == 32767 && d[2] == 65535, "gray16 demand");
    tirage_demand_from_rgb8(rgb8, d, 3, &nn);
    CHECK(d[0] == 0 && d[1] == 65535 - 10 * 257 && d[2] == 65535 - 100 * 257, "rgb8 uses G");
    CHECK(nn == 1, "one non-neutral pixel counted");
    tirage_demand_from_k8(g8, d, 3);
    CHECK(d[0] == 65535 && d[2] == 0, "k8 demand = v*257");
    {
      unsigned short cmyk[8] = { 1, 2, 3, 4,  5, 6, 7, 8 };
      tirage_demand_from_cmyk16(cmyk, d, 2, 0);
      CHECK(d[0] == 1 && d[3] == 4 && d[4] == 5, "cmyk order kept");
      tirage_demand_from_cmyk16(cmyk, d, 2, 1);
      CHECK(d[0] == 2 && d[3] == 1 && d[7] == 5, "kcmy reordered to cmyk");
    }
  }
  printf("test-lut: %d failures\n", failures);
  return failures ? 1 : 0;
}
