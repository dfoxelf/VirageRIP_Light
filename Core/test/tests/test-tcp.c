/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * Windows port contributions; original authorship and license notices follow.
 */

/* Windows adaptation, 2026-11-14. See docs/windows/PORT_CHANGES.txt. */
/*
 * test-tcp.c — JSON reader, TirageChrome profile (.tcp v1/v2) loading, .quad
 * loading through the format dispatcher, and the profile lookup helpers.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <tirage/tirage-curveset.h>
#include <tirage/tirage-json.h>
#include <tirage/tirage-lut.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/stat.h>

static int fails = 0;
#define CHECK(cond, ...) do { if (!(cond)) { fails++; fprintf(stderr, "FAIL %s:%d: ", __FILE__, __LINE__); \
  fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); } } while (0)

static double
slot_value(const tirage_curveset_t *cs, const char *input, const char *slot, size_t i)
{
  const tirage_input_t *in = tirage_curveset_find_input(cs, input);
  const tirage_slot_curve_t *sc = in ? tirage_input_find_slot(in, slot) : NULL;
  size_t n;
  const double *d = sc ? stp_curve_get_data(sc->curve, &n) : NULL;
  return (d && i < n) ? d[i] : -1;
}

int
main(int argc, char **argv)
{
  const char *fx = argc > 1 ? argv[1] : "test/fixtures";
  char path[1024], err[256], buf[128];
  tirage_curveset_t *cs;

  /* ---- JSON reader ---- */
  {
    tirage_json_t *j = tirage_json_parse(" {\"a\": [1, -2.5e2, true, null, \"x\\u00e9\\n\"], \"b\": {\"c\": {}}, \"d\": \"\\ud83d\\ude00\"} ", err, sizeof err);
    const tirage_json_t *a;
    CHECK(j != NULL, "parse: %s", err);
    if (j)
      {
	a = tirage_json_get(j, "a");
	CHECK(a && a->type == TIRAGE_JSON_ARRAY && a->count == 5, "array of 5");
	CHECK(tirage_json_at(a, 1) && tirage_json_at(a, 1)->number == -250.0, "number -2.5e2");
	CHECK(tirage_json_at(a, 2)->type == TIRAGE_JSON_BOOL && tirage_json_at(a, 2)->number == 1, "true");
	CHECK(tirage_json_at(a, 3)->type == TIRAGE_JSON_NULL, "null");
	CHECK(strcmp(tirage_json_at(a, 4)->string, "x\xc3\xa9\n") == 0, "escapes and \\u00e9 -> UTF-8");
	CHECK(strcmp(tirage_json_get_string(j, "d"), "\xf0\x9f\x98\x80") == 0, "surrogate pair -> 4-byte UTF-8");
	CHECK(tirage_json_get(tirage_json_get(j, "b"), "c") != NULL, "nested empty object");
	tirage_json_free(j);
      }
    CHECK(tirage_json_parse("{\"a\": 1,}", err, sizeof err) == NULL && strstr(err, "line 1"), "trailing comma rejected: %s", err);
    CHECK(tirage_json_parse("[1 2]", err, sizeof err) == NULL, "missing comma rejected");
    CHECK(tirage_json_parse("{\"a\": \"unterminated}", err, sizeof err) == NULL, "unterminated string rejected");
    CHECK(tirage_json_parse("{} x", err, sizeof err) == NULL, "trailing text rejected");
  }

  /* ---- helpers ---- */
  CHECK(tirage_profile_basename("Foo.tcp", buf, sizeof buf) == 1 && strcmp(buf, "Foo") == 0, "basename .tcp");
  CHECK(tirage_profile_basename("Foo.quad", buf, sizeof buf) == 3, "basename .quad");
  CHECK(tirage_profile_basename("Foo.txt", buf, sizeof buf) == 0, "not a profile");
  tirage_curveset_sanitize_name("21 step wedge.quad", buf, sizeof buf);
  CHECK(strcmp(buf, "P21_step_wedge_quad") == 0, "sanitized \"%s\"", buf);

  /* ---- v2 grayscale ---- */
  snprintf(path, sizeof path, "%s/v2-gray.tcp", fx);
  cs = tirage_curveset_load_for(path, "escp2-p800", err, sizeof err);
  CHECK(cs != NULL, "v2 gray loads: %s", err);
  if (cs)
    {
      CHECK(strcmp(cs->name, "Fixture-K3-2880") == 0, "name");
      CHECK(cs->mode && strcmp(cs->mode, "grayscale") == 0, "mode grayscale");
      CHECK(cs->raw_channels == 8 && strcmp(cs->driver, "escp2-p800") == 0, "8 channels P800");
      CHECK(cs->resolution && strcmp(cs->resolution, "2880x1440sw") == 0 && cs->bits == 2 && cs->ink_type == 5, "print block");
      CHECK(cs->n_inputs == 1 && cs->inputs[0].n_slots == 3, "one input, three inks");
      CHECK(slot_value(cs, "Gray", "Black", 255) == 65535 && slot_value(cs, "Gray", "LightBlack", 255) == 32768, "K/LK values");
      CHECK(slot_value(cs, "Gray", "LightLightBlack", 200) == 30000, "LLK step");
      CHECK(cs->notes && strcmp(cs->notes, "a fixture") == 0 && cs->created, "meta");
      CHECK(cs->n_channels == 3 && cs->darkness_known && tirage_curveset_find_channel(cs, "LightLightBlack")->darkness == 0.25, "grayscale channels block");
      CHECK(tirage_curveset_validate(cs, tirage_head_find("escp2-p800", 8), err, sizeof err) == 0, "validates: %s", err);
      tirage_curveset_free(cs);
    }
  CHECK(tirage_curveset_load_for(path, "escp2-3880", err, sizeof err) == NULL && strstr(err, "made for escp2-p800"), "wrong queue refused: %s", err);
  cs = tirage_curveset_load(path, err, sizeof err);   /* self-describing: no driver needed */
  CHECK(cs != NULL, "v2 loads without a driver hint: %s", err);
  if (cs) tirage_curveset_free(cs);

  /* ---- v2 cmyk ---- */
  snprintf(path, sizeof path, "%s/v2-cmyk.tcp", fx);
  cs = tirage_curveset_load_for(path, NULL, err, sizeof err);
  CHECK(cs != NULL, "v2 cmyk loads: %s", err);
  if (cs)
    {
      const tirage_channel_t *ch;
      CHECK(strcmp(cs->mode, "cmyk") == 0 && cs->n_inputs == 4, "cmyk, 4 inputs");
      CHECK(cs->raw_channels == 10, "head picked from the inks (OR present): %d", cs->raw_channels);
      CHECK(slot_value(cs, "Black", "Orange", 255) == 32768, "Black -> Orange (gray dilution in the orange slot)");
      CHECK(slot_value(cs, "Black", "LightBlack", 255) == 32768, "slot name key accepted");
      CHECK(cs->n_channels == 10 && cs->darkness_known, "10 channel roles, darkness known");
      ch = tirage_curveset_find_channel(cs, "Orange");
      CHECK(ch && strcmp(ch->ink, "black") == 0 && ch->darkness == 0.3, "Orange is a black dilution, density 0.3");
      ch = tirage_curveset_find_channel(cs, "LightCyan");
      CHECK(ch && strcmp(ch->ink, "cyan") == 0 && ch->darkness == 0.25, "LightCyan is cyan");
      ch = tirage_curveset_find_channel(cs, "Black");
      CHECK(ch && ch->darkness == 1.0, "shorthand \"K\": \"black\" -> default darkness 1.0");
      CHECK(tirage_curveset_validate(cs, tirage_head_find("escp2-9900", 10), err, sizeof err) == 0, "validates: %s", err);
      tirage_curveset_free(cs);
    }

  /* ---- 8-channel CMYK5 on the P800: grays in LC/LM ---- */
  snprintf(path, sizeof path, "%s/v2-cmyk5-p800.tcp", fx);
  cs = tirage_curveset_load_for(path, "escp2-p800", err, sizeof err);
  CHECK(cs != NULL, "cmyk5 loads: %s", err);
  if (cs)
    {
      const tirage_input_t *k = tirage_curveset_find_input(cs, "Black");
      const tirage_channel_t *lm = tirage_curveset_find_channel(cs, "LightMagenta");
      tirage_lut_t *lut;
      static const char *const order[4] = { "Cyan", "Magenta", "Yellow", "Black" };
      CHECK(k && k->n_slots == 5 && tirage_input_find_slot(k, "LightCyan") && tirage_input_find_slot(k, "LightMagenta"),
	    "Black input spans K, LK, LLK, LC, LM");
      CHECK(lm && strcmp(lm->ink, "black") == 0 && lm->darkness == 0.08, "LM is a black dilution at 0.08");
      lut = tirage_lut_build(cs, tirage_head_find("escp2-p800", 8), order, 4, err, sizeof err);
      CHECK(lut != NULL, "LUT builds: %s", err);
      if (lut)
	{
	  int idx = tirage_head_slot_index(tirage_head_find("escp2-p800", 8), "LightMagenta");
	  CHECK(lut->darkness_known && lut->darkness[idx] == 0.08, "darkness reaches the LUT (LM %g)", lut->darkness[idx]);
	  tirage_lut_free(lut);
	}
      tirage_curveset_free(cs);
    }

  /* ---- channels errors ---- */
  cs = tirage_curveset_from_tcp_string("{\"version\":2,\"mode\":\"cmyk\",\"device\":{\"driver\":\"escp2-p800\"},\"inputs\":{\"Black\":{\"K\":[0,1]},\"Cyan\":{\"C\":[0,1]},\"Magenta\":{\"M\":[0,1]},\"Yellow\":{\"Y\":[0,1]}}}", NULL, "x", err, sizeof err);
  CHECK(cs == NULL && strstr(err, "channels block"), "cmyk without channels refused: %s", err);
  cs = tirage_curveset_from_tcp_string("{\"version\":2,\"mode\":\"grayscale\",\"device\":{\"driver\":\"escp2-p800\"},\"channels\":{\"K\":\"purple\"},\"inputs\":{\"Gray\":{\"K\":[0,1]}}}", NULL, "x", err, sizeof err);
  CHECK(cs == NULL && strstr(err, "purple"), "unknown role refused: %s", err);
  cs = tirage_curveset_from_tcp_string("{\"version\":2,\"mode\":\"grayscale\",\"device\":{\"driver\":\"escp2-p800\"},\"channels\":{\"V\":\"black\"},\"inputs\":{\"Gray\":{\"K\":[0,1]}}}", NULL, "x", err, sizeof err);
  CHECK(cs == NULL && strstr(err, "not a slot"), "channels naming a missing slot refused: %s", err);
  cs = tirage_curveset_from_tcp_string("{\"version\":2,\"mode\":\"grayscale\",\"device\":{\"driver\":\"escp2-p800\"},\"channels\":{\"K\":\"black\"},\"inputs\":{\"Gray\":{\"K\":[0,1],\"LK\":[0,1]}}}", NULL, "x", err, sizeof err);
  CHECK(cs == NULL && strstr(err, "does not describe"), "input slot missing from channels refused: %s", err);
  cs = tirage_curveset_from_tcp_string("{\"version\":2,\"mode\":\"grayscale\",\"device\":{\"driver\":\"escp2-p800\"},\"channels\":{\"K\":{\"ink\":\"black\",\"density\":1.5}},\"inputs\":{\"Gray\":{\"K\":[0,1]}}}", NULL, "x", err, sizeof err);
  CHECK(cs == NULL && strstr(err, "density"), "density out of range refused: %s", err);

  /* ---- v2 errors ---- */
  cs = tirage_curveset_from_tcp_string("{\"version\":2,\"mode\":\"rgb\",\"device\":{\"driver\":\"escp2-p800\"},\"inputs\":{\"Red\":{\"K\":[0,1]}}}", NULL, "x", err, sizeof err);
  CHECK(cs == NULL && strstr(err, "rgb"), "rgb refused: %s", err);
  cs = tirage_curveset_from_tcp_string("{\"version\":2,\"mode\":\"grayscale\",\"device\":{\"driver\":\"escp2-p800\"},\"inputs\":{\"Gray\":{\"V\":[0,1]}}}", NULL, "x", err, sizeof err);
  CHECK(cs == NULL && strstr(err, "V"), "unknown ink refused: %s", err);
  cs = tirage_curveset_from_tcp_string("{\"version\":2,\"mode\":\"cmyk\",\"device\":{\"driver\":\"escp2-p800\"},\"channels\":{\"K\":\"black\"},\"inputs\":{\"Black\":{\"K\":[0,1]}}}", NULL, "x", err, sizeof err);
  CHECK(cs == NULL && strstr(err, "Cyan"), "incomplete cmyk refused: %s", err);
  cs = tirage_curveset_from_tcp_string("{\"version\":2,\"mode\":\"grayscale\",\"device\":{\"driver\":\"escp2-p800\"},\"inputs\":{\"Black\":{\"K\":[0,1]}}}", NULL, "x", err, sizeof err);
  CHECK(cs == NULL && strstr(err, "Black"), "cmyk input in a grayscale profile refused: %s", err);
  cs = tirage_curveset_from_tcp_string("{\"version\":2,\"device\":{\"driver\":\"escp2-p800\"},\"inputs\":{\"Gray\":{\"K\":[0,\"x\"]}}}", NULL, "x", err, sizeof err);
  CHECK(cs == NULL && strstr(err, "not a number"), "bad value refused: %s", err);
  cs = tirage_curveset_from_tcp_string("{\"version\":2,\"device\":{\"driver\":\"escp2-p800\"},\"inputs\":{\"Gray\":{\"K\":[0,99999]}}}", NULL, "Clamp Me", err, sizeof err);
  CHECK(cs != NULL && slot_value(cs, "Gray", "Black", 1) == 65535 && strcmp(cs->name, "Clamp_Me") == 0, "clamped, name from hint: %s", cs ? cs->name : err);
  if (cs) tirage_curveset_free(cs);

  /* ---- v1 (today's QuadToneProfiler-Pro output) ---- */
  snprintf(path, sizeof path, "%s/v1-quadkind.tcp", fx);
  CHECK(tirage_curveset_load_for(path, NULL, err, sizeof err) == NULL && strstr(err, "driver"), "v1 needs the queue driver: %s", err);
  cs = tirage_curveset_load_for(path, "escp2-p800", err, sizeof err);
  CHECK(cs != NULL, "v1 loads: %s", err);
  if (cs)
    {
      CHECK(strcmp(cs->name, "MK-Hahn-Hemp-K3-21x1_2_M0") == 0, "name from profileName without .txt: %s", cs->name);
      CHECK(strcmp(cs->mode, "grayscale") == 0 && cs->raw_channels == 8, "grayscale, 8 channels");
      CHECK(slot_value(cs, "Gray", "Black", 255) == 65535 && slot_value(cs, "Gray", "LightBlack", 255) == 32768, "positional curves mapped by header");
      CHECK(cs->resolution == NULL && !cs->calibrated, "no print conditions recorded");
      CHECK(tirage_curveset_validate(cs, tirage_head_find("escp2-p800", 8), err, sizeof err) == 0, "validates: %s", err);
      tirage_curveset_free(cs);
    }

  /* ---- .quad through the dispatcher ---- */
  snprintf(path, sizeof path, "%s/Fixture Old.quad", fx);
  cs = tirage_curveset_load_for(path, "escp2-p800", err, sizeof err);
  CHECK(cs != NULL, ".quad loads: %s", err);
  if (cs)
    {
      CHECK(strcmp(cs->name, "Fixture_Old") == 0, "name from file name: %s", cs->name);
      CHECK(strcmp(cs->mode, "grayscale") == 0 && slot_value(cs, "Gray", "LightBlack", 255) == 32768, "quad values");
      CHECK(!cs->darkness_known && cs->n_channels == 0, ".quad states no darkness (driver table applies)");
      tirage_curveset_free(cs);
    }
  CHECK(tirage_curveset_load_for(path, NULL, err, sizeof err) == NULL, ".quad without a driver refused");
  CHECK(tirage_profile_locate(fx, "v2-gray", path, sizeof path) == 0 && strstr(path, "v2-gray.tcp"), "locate finds .tcp");
  CHECK(tirage_profile_locate(fx, "nothing-here", path, sizeof path) == -1, "locate misses");

#ifndef _WIN32
  /* ---- a profile dropped in by hand that only its owner may read ---- */
  {
    char tmpl[] = "/tmp/tirage-test-XXXXXX";
    char *dir = mkdtemp(tmpl);
    CHECK(dir != NULL, "temp folder");
    if (dir)
      {
	char owner_only[1024], notes[1024], outside[1024], link_path[1024];
	struct stat st;
	FILE *f;
	snprintf(owner_only, sizeof owner_only, "%s/Owner Only.tcp", dir);
	snprintf(notes, sizeof notes, "%s/notes.txt", dir);
	snprintf(outside, sizeof outside, "%s-outside.tcp", dir);
	snprintf(link_path, sizeof link_path, "%s/Link.tcp", dir);
	if ((f = fopen(owner_only, "w")) != NULL) { fputs("<x/>", f); fclose(f); }
	if ((f = fopen(notes, "w")) != NULL) { fputs("x", f); fclose(f); }
	if ((f = fopen(outside, "w")) != NULL) { fputs("<x/>", f); fclose(f); }
	/* Write-only stands in for "another user's file": unreadable even to
	   its owner, so the check works without a second account. */
	chmod(owner_only, 0200);
	chmod(notes, 0200);
	chmod(outside, 0200);
	CHECK(symlink(outside, link_path) == 0, "link to a file outside the folder");
	if (geteuid() != 0)
	  CHECK(tirage_profile_locate(dir, "Owner_Only", path, sizeof path) == -2 && strcmp(path, owner_only) == 0,
		"locate reports the unreadable profile (-2, %s)", path);
	CHECK(tirage_profiles_make_readable(dir, NULL) == 1, "one profile made readable");
	CHECK(stat(owner_only, &st) == 0 && (st.st_mode & 0777) == 0644, "profile now 0644 (read added, nothing else)");
	CHECK(stat(notes, &st) == 0 && (st.st_mode & 0777) == 0200, "a non-profile file is left alone");
	CHECK(stat(outside, &st) == 0 && (st.st_mode & 0777) == 0200, "a link is not followed out of the folder");
	CHECK(tirage_profile_locate(dir, "Owner_Only", path, sizeof path) == 0, "then the profile is found");
	CHECK(tirage_profiles_make_readable(dir, NULL) == 0, "nothing left to change");
	CHECK(tirage_profiles_make_readable("/nonexistent/tirage", NULL) == -1, "an unreadable folder is reported");
	unlink(link_path);
	unlink(owner_only);
	unlink(notes);
	unlink(outside);
	rmdir(dir);
      }
  }

#else
  puts("SKIP: POSIX mode-bit/symlink permission tests do not apply to Windows ACLs");
#endif

  if (fails)
    {
      fprintf(stderr, "test-tcp: %d failure(s)\n", fails);
      return 1;
    }
  puts("test-tcp: ok");
  return 0;
}
