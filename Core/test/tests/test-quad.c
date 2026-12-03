/* test-quad.c — .quad importer unit tests. */
#include <tirage/tirage-curveset.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures = 0;
#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); failures++; } } while (0)

static char *
make_quad(const char *header, const char *channels[], int nch, int broken_count)
{
  size_t cap = 65536;
  char *s = malloc(cap);
  int c, i;
  size_t n = 0;
  n += snprintf(s + n, cap - n, "## QuadToneRIP %s\n# a note\n# another note\n", header);
  for (c = 0; c < nch; c++)
    {
      n += snprintf(s + n, cap - n, "# %s Curve\n", channels[c]);
      for (i = 0; i < (broken_count && c == nch - 1 ? 200 : 256); i++)
	n += snprintf(s + n, cap - n, "%d\n", (c + 1) * 100 + i * (c == 0 ? 200 : 1));
    }
  return s;
}

/* QuadToneRIP's positional markers: "# Curve 1" .. "# Curve n", first = 1 normally. */
static char *
make_quad_positional(const char *header, int nch, int first)
{
  size_t cap = 65536;
  char *s = malloc(cap);
  int c, i;
  size_t n = 0;
  n += snprintf(s + n, cap - n, "## QuadToneRIP %s\n# positional\n", header);
  for (c = 0; c < nch; c++)
    {
      n += snprintf(s + n, cap - n, "# Curve %d\n", first + c);
      for (i = 0; i < 256; i++)
	n += snprintf(s + n, cap - n, "%d\n", (c + 1) * 100 + i * (c == 0 ? 200 : 1));
    }
  return s;
}

int
main(void)
{
  char err[256];
  const char *ch8[8] = { "K", "C", "M", "Y", "LC", "LM", "LK", "LLK" };
  const char *ch2[2] = { "K", "LLK" };
  char *text = make_quad("K,C,M,Y,LC,LM,LK,LLK", ch8, 8, 0);
  tirage_curveset_t *cs = tirage_curveset_from_quad_string(text, "escp2-p800", "Quad-Test", "t.quad", err, sizeof err);
  CHECK(cs != NULL, "8-channel quad imports");
  if (cs)
    {
      const tirage_input_t *in = tirage_curveset_find_input(cs, "Gray");
      const tirage_slot_curve_t *k, *llk;
      size_t n;
      const double *d;
      CHECK(cs->raw_channels == 8 && strcmp(cs->inkset, "PhysicalCMYKkk") == 0, "head chosen");
      CHECK(in && in->n_slots == 8, "8 slots");
      k = tirage_input_find_slot(in, "Black");
      llk = tirage_input_find_slot(in, "LightLightBlack");
      CHECK(k && llk, "K -> Black, LLK -> LightLightBlack");
      d = stp_curve_get_data(k->curve, &n);
      CHECK(n == 256 && d[0] == 100 && d[255] == 100 + 255 * 200, "K values kept in order");
      CHECK(cs->notes && strstr(cs->notes, "a note") && strstr(cs->notes, "another note"), "notes captured");
      CHECK(strcmp(cs->source_format, "quad") == 0 && !cs->calibrated, "provenance");
      CHECK(tirage_curveset_validate(cs, tirage_head_find("escp2-p800", 8), err, sizeof err) == 0, "validates");
      tirage_curveset_free(cs);
    }
  free(text);

  /* subset of channels: maps onto the 8-channel head, other slots absent */
  text = make_quad("K,LLK", ch2, 2, 0);
  cs = tirage_curveset_from_quad_string(text, "escp2-p800", "Quad-Sub", NULL, err, sizeof err);
  CHECK(cs != NULL && cs->raw_channels == 8 && cs->inputs[0].n_slots == 2, "2-channel quad maps onto the 8-channel head");
  tirage_curveset_free(cs);
  free(text);

  /* short curve rejected */
  text = make_quad("K,LLK", ch2, 2, 1);
  cs = tirage_curveset_from_quad_string(text, "escp2-p800", "Quad-Bad", NULL, err, sizeof err);
  CHECK(cs == NULL && strstr(err, "values"), "wrong value count rejected");
  free(text);

  /* positional markers map onto the header's order */
  text = make_quad_positional("K,C,M,Y,LC,LM,LK,LLK", 8, 1);
  cs = tirage_curveset_from_quad_string(text, "escp2-p800", "Quad-Pos", NULL, err, sizeof err);
  CHECK(cs != NULL && cs->inputs[0].n_slots == 8, "positional quad imports");
  if (cs)
    {
      const tirage_slot_curve_t *k = tirage_input_find_slot(&cs->inputs[0], "Black");
      const tirage_slot_curve_t *llk = tirage_input_find_slot(&cs->inputs[0], "LightLightBlack");
      size_t n = 0;
      const double *d = k ? stp_curve_get_data(k->curve, &n) : NULL;
      CHECK(k && llk && d && n == 256 && d[0] == 100 && d[255] == 100 + 255 * 200, "# Curve 1 is the header's first channel");
      tirage_curveset_free(cs);
    }
  free(text);
  text = make_quad_positional("K,LLK", 2, 2);
  cs = tirage_curveset_from_quad_string(text, "escp2-p800", "Quad-Pos3", NULL, err, sizeof err);
  CHECK(cs == NULL && strstr(err, "no such channel"), "# Curve 3 on a two-channel header is refused");
  free(text);

  /* wrong header */
  cs = tirage_curveset_from_quad_string("hello\n", "escp2-p800", "X", NULL, err, sizeof err);
  CHECK(cs == NULL && strstr(err, ".quad curve file"), "non-quad rejected");

  /* channel not on the head */
  {
    const char *chv[1] = { "V" };
    text = make_quad("V", chv, 1, 0);
    cs = tirage_curveset_from_quad_string(text, "escp2-p800", "Quad-V", NULL, err, sizeof err);
    CHECK(cs == NULL, "violet channel rejected for P800");
    free(text);
  }
  /* 10-channel x900 header */
  {
    const char *ch10[10] = { "K", "C", "M", "Y", "LC", "LM", "LK", "LLK", "OR", "GR" };
    text = make_quad("K,C,M,Y,LC,LM,LK,LLK,OR,GR", ch10, 10, 0);
    cs = tirage_curveset_from_quad_string(text, "escp2-9900", "Quad-9900", NULL, err, sizeof err);
    CHECK(cs && cs->raw_channels == 10 && tirage_input_find_slot(&cs->inputs[0], "Orange"), "10-channel quad on the 9900");
    tirage_curveset_free(cs);
    free(text);
  }
  printf("test-quad: %d failures\n", failures);
  return failures ? 1 : 0;
}
