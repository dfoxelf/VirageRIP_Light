/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * Windows port contributions; original authorship and license notices follow.
 */

/* Windows adaptation, 2026-11-14. See docs/windows/PORT_CHANGES.txt. */
/* test-curveset.c — .tiragecurves loader/validator/writer unit tests. */
#include <tirage/tirage-curveset.h>
#include <tirage/tirage-lut.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures = 0;
#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); failures++; } } while (0)

static const char *HEADER =
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
  "<tirageCurveSet version=\"1\" name=\"Test-Set\">\n"
  " <printer driver=\"escp2-p800\" inkset=\"PhysicalCMYKkk\" rawChannels=\"8\">\n"
  "  <slotOrder>Black LightBlack LightLightBlack Cyan LightCyan Magenta LightMagenta Yellow</slotOrder>\n"
  " </printer>\n"
  " <calibration resolution=\"2880x1440sw\" bits=\"1\" inkType=\"5\" calibrated=\"true\" mediaType=\"Velvet\"/>\n"
  " <meta source=\"x.quad\" sourceFormat=\"qtr-quad\"><notes>hello world</notes></meta>\n";

static const char *CURVE4 =
  "<curve wrap=\"nowrap\" type=\"linear\" gamma=\"0\">"
  "<sequence count=\"4\" lower-bound=\"0\" upper-bound=\"65535\">0 20000 40000 65535</sequence></curve>";

static char *
make_doc(const char *inputs)
{
  size_t n = strlen(HEADER) + strlen(inputs) + 64;
  char *s = malloc(n);
  snprintf(s, n, "%s%s</tirageCurveSet>\n", HEADER, inputs);
  return s;
}

static tirage_curveset_t *
load(const char *inputs, char *err, size_t errlen)
{
  char *doc = make_doc(inputs);
  tirage_curveset_t *cs = tirage_curveset_load_string(doc, err, errlen);
  free(doc);
  return cs;
}

int
main(void)
{
  char err[256];
  char buf[2048];
  tirage_curveset_t *cs;
  const tirage_head_t *head = tirage_head_find("escp2-p800", 8);
  CHECK(head != NULL, "P800 head present in registry");

  /* 1. valid set with two slots, shuffled order vs. head */
  snprintf(buf, sizeof buf,
	   " <input name=\"Gray\">\n  <slot name=\"LightBlack\" darkness=\"0.6\">%s</slot>\n"
	   "  <slot name=\"Black\">%s</slot>\n </input>\n", CURVE4, CURVE4);
  cs = load(buf, err, sizeof err);
  CHECK(cs != NULL, "valid set loads");
  if (cs)
    {
      CHECK(strcmp(cs->name, "Test-Set") == 0, "name parsed");
      CHECK(cs->raw_channels == 8 && strcmp(cs->driver, "escp2-p800") == 0, "printer parsed");
      CHECK(cs->bits == 1 && cs->ink_type == 5 && cs->calibrated, "calibration parsed");
      CHECK(cs->notes && strcmp(cs->notes, "hello world") == 0, "notes text joined");
      CHECK(cs->slot_order && strstr(cs->slot_order, "LightLightBlack"), "slotOrder text joined");
      CHECK(cs->n_inputs == 1 && cs->inputs[0].n_slots == 2, "inputs/slots counted");
      CHECK(tirage_curveset_validate(cs, head, err, sizeof err) == 0, "validates against P800 head");
      CHECK(tirage_input_find_slot(&cs->inputs[0], "LightBlack")->darkness == 0.6, "darkness parsed");
      {
	/* build LUT: slot order in file must not matter */
	tirage_lut_t *lut = tirage_lut_build(cs, head, NULL, 0, err, sizeof err);
	CHECK(lut != NULL, "LUT builds");
	if (lut)
	  {
	    int ib = tirage_head_slot_index(head, "Black"), ilb = tirage_head_slot_index(head, "LightBlack");
	    CHECK(lut->table[0][ib] && lut->table[0][ilb], "tables on Black and LightBlack");
	    CHECK(lut->table[0][tirage_head_slot_index(head, "Cyan")] == NULL, "no table on Cyan");
	    CHECK(lut->table[0][ib][65535] == 65535 && lut->table[0][ib][0] == 0, "endpoints exact");
	    CHECK(lut->table[0][ib][32768] > 29000 && lut->table[0][ib][32768] < 31000, "linear midpoint (x=0.5 between knots 20000 and 40000)");
	    CHECK(lut->darkness[ilb] == 0.6 && lut->darkness[ib] == 1.0, "darkness carried");
	    tirage_lut_free(lut);
	  }
      }
      /* round trip through the writer */
      {
#ifdef _WIN32
        char filename[32768];
        snprintf(filename,sizeof filename,"%s/tirage-test-roundtrip.tiragecurves",getenv("TMPDIR")?getenv("TMPDIR"):".");
        const char *path=filename;
#else
	const char *path = "/tmp/tirage-test-roundtrip.tiragecurves";
#endif
	tirage_curveset_t *cs2;
	CHECK(tirage_curveset_write_file(cs, path) == 0, "writer succeeds");
	cs2 = tirage_curveset_load(path, err, sizeof err);
	CHECK(cs2 != NULL, "written file reloads");
	if (cs2)
	  {
	    size_t n1, n2;
	    const double *d1 = stp_curve_get_data(cs->inputs[0].slots[0].curve, &n1);
	    const double *d2 = stp_curve_get_data(cs2->inputs[0].slots[0].curve, &n2);
	    CHECK(n1 == n2 && memcmp(d1, d2, n1 * sizeof(double)) == 0, "curve data identical after round trip");
	    CHECK(strcmp(cs2->notes, cs->notes) == 0, "notes survive round trip");
	    tirage_curveset_free(cs2);
	  }
	remove(path);
      }
      tirage_curveset_free(cs);
    }

  /* 2. rejects */
  snprintf(buf, sizeof buf, " <input name=\"Gray\">\n  <slot name=\"Black\">%s</slot>\n  <slot name=\"Black\">%s</slot>\n </input>\n", CURVE4, CURVE4);
  cs = load(buf, err, sizeof err);
  CHECK(cs == NULL && strstr(err, "twice"), "duplicate slot rejected");

  snprintf(buf, sizeof buf, " <input name=\"Gray\">\n  <slot name=\"Violet\">%s</slot>\n </input>\n", CURVE4);
  cs = load(buf, err, sizeof err);
  CHECK(cs != NULL, "unknown slot loads");
  CHECK(cs && tirage_curveset_validate(cs, head, err, sizeof err) < 0 && strstr(err, "Violet"), "unknown slot fails validation");
  tirage_curveset_free(cs);

  snprintf(buf, sizeof buf, " <input name=\"Gray\">\n  <slot name=\"Black\"><curve wrap=\"nowrap\" type=\"linear\" gamma=\"0\">"
	   "<sequence count=\"5\" lower-bound=\"0\" upper-bound=\"65535\">0 20000 40000 65535</sequence></curve></slot>\n </input>\n");
  cs = load(buf, err, sizeof err);
  CHECK(cs == NULL && strstr(err, "count"), "count mismatch rejected");

  snprintf(buf, sizeof buf, " <input name=\"Gray\">\n  <slot name=\"Black\"><curve wrap=\"nowrap\" type=\"linear\" gamma=\"0\">"
	   "<sequence count=\"2\" lower-bound=\"0\" upper-bound=\"1\">0 1</sequence></curve></slot>\n </input>\n");
  cs = load(buf, err, sizeof err);
  CHECK(cs == NULL && strstr(err, "bounds"), "wrong bounds rejected");

  snprintf(buf, sizeof buf, " <input name=\"Gray\">\n  <slot name=\"Black\"><curve wrap=\"nowrap\" type=\"linear\" gamma=\"0\">"
	   "<sequence count=\"2\" lower-bound=\"0\" upper-bound=\"65535\">0 70000</sequence></curve></slot>\n </input>\n");
  cs = load(buf, err, sizeof err);
  CHECK(cs == NULL, "out-of-range value rejected");

  cs = tirage_curveset_load_string("<?xml version=\"1.0\"?>\n<other/>\n", err, sizeof err);
  CHECK(cs == NULL && strstr(err, "root"), "wrong root rejected");

  cs = tirage_curveset_load_string("<tirageCurveSet version=\"1\" name=\"X\"/>", err, sizeof err);
  CHECK(cs == NULL && (strstr(err, "declaration") || strstr(err, "parse")), "missing declaration rejected");

  {
    char *doc = make_doc(" <input name=\"Gray\">\n  <slot name=\"Black\"><curve wrap=\"nowrap\" type=\"linear\" gamma=\"0\">"
			 "<sequence count=\"4\" lower-bound=\"0\" upper-bound=\"65535\">0 20000 40000 65535</sequence></curve></slot>\n </input>\n");
    size_t n = strlen(doc) + 32;
    char *two = malloc(n);
    snprintf(two, n, "%s<extra/>\n", doc);
    cs = tirage_curveset_load_string(two, err, sizeof err);
    CHECK(cs == NULL && strstr(err, "root"), "second root element rejected");
    free(doc); free(two);
  }

  /* 3. wrong channel count for the head */
  snprintf(buf, sizeof buf, " <input name=\"Gray\">\n  <slot name=\"Black\">%s</slot>\n </input>\n", CURVE4);
  cs = load(buf, err, sizeof err);
  CHECK(cs && tirage_curveset_validate(cs, tirage_head_find("escp2-9900", 10), err, sizeof err) < 0, "other driver rejected");
  tirage_curveset_free(cs);

  CHECK(tirage_curveset_name_valid("A-1_b") && !tirage_curveset_name_valid("1abc") &&
	!tirage_curveset_name_valid("has space") && !tirage_curveset_name_valid(""), "name rules");

  printf("test-curveset: %d failures\n", failures);
  return failures ? 1 : 0;
}
