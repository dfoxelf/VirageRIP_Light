/*
 * tirage-tcp.c — TirageChrome Profile (.tcp) reader.
 *
 * Version 2: {"version":2,"name","mode":"grayscale"|"cmyk","device":{driver,
 * channels,inks},"print":{resolution,bits,inkType,dropSizes,dither,direction},
 * "inputs":{"Gray":{"K":[...],...}}}. Curves are keyed by ink (QTR
 * abbreviation or Gutenprint slot name), never by position.
 * Version 1 (QuadToneProfiler-Pro before the schema): kind/quadCurves/inkList
 * ("# K Curve" headers, positional) + profileName; read as grayscale for the
 * queue's driver. Correction curves, proofs and measurements are app data
 * and ignored here: the driver applies the curves as they are.
 *
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifdef HAVE_CONFIG_H
#include <config.h>
#endif
#include <tirage/tirage-curveset.h>
#include <tirage/tirage-json.h>
#include <tirage/tirage-heads.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <ctype.h>
#include <math.h>

#define ERR(...) do { if (err && errlen) snprintf(err, errlen, __VA_ARGS__); } while (0)

/* "# K Curve" / "K Curve" / "K" -> "K" */
static int
abbrev_from_marker(const char *marker, char *out, size_t n)
{
  const char *s = marker;
  size_t len;
  if (!marker)
    return 0;
  while (*s == '#' || isspace((unsigned char) *s))
    s++;
  len = strlen(s);
  while (len && isspace((unsigned char) s[len - 1]))
    len--;
  if (len > 5 && strncasecmp(s + len - 5, "Curve", 5) == 0)
    {
      len -= 5;
      while (len && isspace((unsigned char) s[len - 1]))
	len--;
    }
  if (!len || len >= n)
    return 0;
  memcpy(out, s, len);
  out[len] = '\0';
  return 1;
}

static int
slot_index(const tirage_head_t *head, const char *key)
{
  int idx = tirage_head_slot_index_qtr(head, key);
  if (idx < 0)
    idx = tirage_head_slot_index(head, key);
  return idx;
}

/* The head for `driver` with the most channels that has every ink key
   (abbreviation or slot name) listed in `keys` (comma separated). */
static const tirage_head_t *
pick_head_for_keys(const char *driver, const char *keys, char *err, size_t errlen)
{
  const tirage_head_t *best = NULL;
  int i;
  for (i = 0; i < tirage_head_count; i++)
    {
      const tirage_head_t *h = &tirage_heads[i];
      const char *p = keys;
      int ok = 1;
      if (strcmp(h->driver, driver) != 0)
	continue;
      while (*p && ok)
	{
	  char tok[48];
	  size_t k = 0;
	  while (*p == ',' || isspace((unsigned char) *p))
	    p++;
	  while (*p && *p != ',' && k < sizeof tok - 1)
	    tok[k++] = *p++;
	  tok[k] = '\0';
	  if (k && slot_index(h, tok) < 0)
	    ok = 0;
	}
      if (ok && (!best || h->channels > best->channels))
	best = h;
    }
  if (!best)
    ERR("no head of %s has every ink in [%s]", driver, keys);
  return best;
}

static stp_curve_t *
curve_from_array(const tirage_json_t *arr, const char *what, char *err, size_t errlen)
{
  double *vals;
  const tirage_json_t *c;
  size_t i, n;
  stp_curve_t *cv;
  if (!arr || arr->type != TIRAGE_JSON_ARRAY || arr->count < 2)
    {
      ERR("%s: needs an array of at least 2 numbers", what);
      return NULL;
    }
  if (arr->count > 65536)
    {
      ERR("%s: %lu values is too many", what, (unsigned long) arr->count);
      return NULL;
    }
  n = arr->count;
  vals = malloc(n * sizeof *vals);
  if (!vals)
    {
      ERR("out of memory");
      return NULL;
    }
  for (i = 0, c = arr->first; c; c = c->next, i++)
    {
      double v;
      if (c->type != TIRAGE_JSON_NUMBER || isnan(c->number) || isinf(c->number))
	{
	  free(vals);
	  ERR("%s: value %lu is not a number", what, (unsigned long) i);
	  return NULL;
	}
      v = c->number;
      if (v < 0)
	v = 0;
      if (v > TIRAGE_CURVE_MAX)
	v = TIRAGE_CURVE_MAX;
      vals[i] = v;
    }
  cv = tirage_curve_from_values(vals, n);
  free(vals);
  if (!cv)
    ERR("%s: cannot build the curve", what);
  return cv;
}

static void
set_meta(tirage_curveset_t *cs, const tirage_json_t *root)
{
  const char *s;
  if ((s = tirage_json_get_string(root, "created")) || (s = tirage_json_get_string(root, "createdISO8601")))
    cs->created = stp_strdup(s);
  if ((s = tirage_json_get_string(root, "generator")))
    cs->generator = stp_strdup(s);
  if ((s = tirage_json_get_string(root, "notes")))
    cs->notes = stp_strdup(s);
  cs->source_format = stp_strdup("tirage-chrome-profile");
}

/* ---- channel roles ------------------------------------------------------ */

static int
role_valid(const char *role)
{
  int i;
  for (i = 0; tirage_ink_roles[i]; i++)
    if (strcmp(tirage_ink_roles[i], role) == 0)
      return 1;
  return 0;
}

/* Darkness when the profile gives none: black dilutions by the stock ink of
   the slot (K/MK/PK 1.0, LK 0.5, LLK 0.25, elsewhere 0.5), colours by role.
   Only the EvenTone share threshold (0.1) depends on it today. */
static double
default_darkness(const char *role, const tirage_slot_t *slot)
{
  if (strcmp(role, "black") == 0)
    {
      const char *q = slot->qtr;
      if (!strcmp(q, "K") || !strcmp(q, "MK") || !strcmp(q, "PK")) return 1.0;
      if (!strcmp(q, "LK")) return 0.5;
      if (!strcmp(q, "LLK")) return 0.25;
      return 0.5;
    }
  if (!strcmp(role, "yellow") || !strcmp(role, "orange") || !strcmp(role, "green")) return 0.2;
  if (!strcmp(role, "gloss")) return 0.05;
  return 0.5;
}

/* "channels": { "K": "black", "LC": { "ink": "black", "density": 0.14 }, ... } */
static int
load_channels(tirage_curveset_t *cs, const tirage_json_t *channels, const tirage_head_t *head,
	      char *err, size_t errlen)
{
  const tirage_json_t *c;
  if (channels->type != TIRAGE_JSON_OBJECT || channels->count == 0)
    {
      ERR("channels must be an object of slot -> ink role");
      return -1;
    }
  for (c = channels->first; c; c = c->next)
    {
      const char *role = NULL;
      double density = -1;
      int idx = c->key ? slot_index(head, c->key) : -1;
      tirage_channel_t *ch;
      if (idx < 0)
	{
	  ERR("channels: \"%s\" is not a slot of %s (%s)", c->key ? c->key : "?", cs->driver, head->qtr_header);
	  return -1;
	}
      if (c->type == TIRAGE_JSON_STRING)
	role = c->string;
      else if (c->type == TIRAGE_JSON_OBJECT)
	{
	  role = tirage_json_get_string(c, "ink");
	  if (tirage_json_get_number(c, "density", &density) && (density < 0 || density > 1))
	    {
	      ERR("channels.%s: density must be between 0 and 1", c->key);
	      return -1;
	    }
	}
      if (!role || !role_valid(role))
	{
	  ERR("channels.%s: ink role \"%s\" is not one of black, cyan, magenta, yellow, red, blue, orange, green, violet, gloss",
	      c->key, role ? role : "(none)");
	  return -1;
	}
      if (tirage_curveset_find_channel(cs, head->slots[idx].name))
	{
	  ERR("channels: slot %s given twice", c->key);
	  return -1;
	}
      if (cs->n_channels >= TIRAGE_MAX_SLOTS)
	{
	  ERR("channels: too many entries");
	  return -1;
	}
      ch = &cs->channels[cs->n_channels++];
      ch->slot = stp_strdup(head->slots[idx].name);
      ch->ink = stp_strdup(role);
      ch->darkness = density >= 0 ? density : default_darkness(role, &head->slots[idx]);
    }
  cs->darkness_known = 1;
  return 0;
}

/* ---- version 2 ---------------------------------------------------------- */

static tirage_curveset_t *
load_v2(const tirage_json_t *root, const char *driver, const char *name_hint,
	char *err, size_t errlen)
{
  /* "device" holds the printer block; "printer" is accepted too when it is
     an object (in version 1 files "printer" is a queue name string). */
  const tirage_json_t *printer = tirage_json_get(root, "device");
  if (!printer || printer->type != TIRAGE_JSON_OBJECT)
    {
      printer = tirage_json_get(root, "printer");
      if (printer && printer->type != TIRAGE_JSON_OBJECT)
	printer = NULL;
    }
  const tirage_json_t *print = tirage_json_get(root, "print");
  const tirage_json_t *inputs = tirage_json_get(root, "inputs");
  const tirage_json_t *in;
  const char *mode = tirage_json_get_string(root, "mode");
  const char *name = tirage_json_get_string(root, "name");
  const char *file_driver = tirage_json_get_string(printer, "driver");
  const tirage_head_t *head = NULL;
  tirage_curveset_t *cs;
  double d;
  char namebuf[48];
  char inklist[512] = "";

  if (!mode)
    mode = "grayscale";
  if (strcmp(mode, "grayscale") != 0 && strcmp(mode, "cmyk") != 0)
    {
      ERR("mode \"%s\" is not supported (grayscale or cmyk)", mode);
      return NULL;
    }
  if (!file_driver && !driver)
    {
      ERR("device.driver is missing");
      return NULL;
    }
  if (file_driver && driver && strcmp(file_driver, driver) != 0)
    {
      ERR("made for %s, this queue is %s", file_driver, driver);
      return NULL;
    }
  if (!file_driver)
    file_driver = driver;
  if (!inputs || inputs->type != TIRAGE_JSON_OBJECT || inputs->count == 0)
    {
      ERR("inputs is missing or empty");
      return NULL;
    }
  if (!name || !*name)
    {
      tirage_curveset_sanitize_name(name_hint ? name_hint : "Profile", namebuf, sizeof namebuf);
      name = namebuf;
    }
  if (!tirage_curveset_name_valid(name))
    {
      ERR("name \"%s\" is not valid (letter first, then letters, digits, - or _, max 40)", name);
      return NULL;
    }
  /* Every ink named anywhere in the inputs, for the head choice. */
  for (in = inputs->first; in; in = in->next)
    {
      const tirage_json_t *ink;
      if (in->type != TIRAGE_JSON_OBJECT)
	{
	  ERR("inputs.%s must be an object of ink -> curve", in->key ? in->key : "?");
	  return NULL;
	}
      for (ink = in->first; ink; ink = ink->next)
	if (ink->key && strlen(inklist) + strlen(ink->key) + 2 < sizeof inklist)
	  {
	    if (*inklist)
	      strcat(inklist, ",");
	    strcat(inklist, ink->key);
	  }
    }
  if (tirage_json_get_number(printer, "channels", &d))
    {
      head = tirage_head_find(file_driver, (int) d);
      if (!head)
	{
	  ERR("no %d-channel head for %s", (int) d, file_driver);
	  return NULL;
	}
    }
  else
    {
      head = pick_head_for_keys(file_driver, inklist, err, errlen);
      if (!head)
	return NULL;
    }
  /* printer.inks, when present, must all exist on the head. */
  {
    const tirage_json_t *inks = tirage_json_get(printer, "inks");
    const tirage_json_t *c;
    if (inks && inks->type == TIRAGE_JSON_ARRAY)
      for (c = inks->first; c; c = c->next)
	if (c->type != TIRAGE_JSON_STRING || slot_index(head, c->string) < 0)
	  {
	    ERR("device.inks names \"%s\", which %s (%d channels) does not have",
		c->type == TIRAGE_JSON_STRING ? c->string : "?", file_driver, head->channels);
	    return NULL;
	  }
  }

  cs = tirage_curveset_create(name, file_driver, head->channels);
  cs->version = 2;
  cs->inkset = stp_strdup(head->inkset);
  cs->mode = stp_strdup(mode);
  cs->calibrated = 1;
  set_meta(cs, root);
  /* Channel roles: required for cmyk (any ink can sit in any cartridge, so
     the profile must say which slots are the black dilutions), optional
     for grayscale. */
  {
    const tirage_json_t *channels = tirage_json_get(root, "channels");
    if (channels && load_channels(cs, channels, head, err, errlen) < 0)
      {
	tirage_curveset_free(cs);
	return NULL;
      }
    if (!channels && strcmp(mode, "cmyk") == 0)
      {
	ERR("a cmyk profile needs a channels block naming the black and colour slots");
	tirage_curveset_free(cs);
	return NULL;
      }
  }
  if (print)
    {
      const char *s;
      if ((s = tirage_json_get_string(print, "resolution"))) cs->resolution = stp_strdup(s);
      if (tirage_json_get_number(print, "bits", &d)) cs->bits = (int) d;
      if (tirage_json_get_number(print, "inkType", &d)) cs->ink_type = (int) d;
      if ((s = tirage_json_get_string(print, "dropSizes"))) cs->drop_sizes = stp_strdup(s);
      if ((s = tirage_json_get_string(print, "dither"))) cs->dither = stp_strdup(s);
      if ((s = tirage_json_get_string(print, "direction"))) cs->direction = stp_strdup(s);
    }
  for (in = inputs->first; in; in = in->next)
    {
      tirage_input_t *input;
      const tirage_json_t *ink;
      const char *iname = in->key ? in->key : "";
      int expected_gray = strcmp(mode, "grayscale") == 0;
      if (expected_gray ? strcmp(iname, "Gray") != 0
	  : (strcmp(iname, "Black") && strcmp(iname, "Cyan") && strcmp(iname, "Magenta") && strcmp(iname, "Yellow")))
	{
	  ERR("input \"%s\" does not belong to a %s profile", iname, mode);
	  tirage_curveset_free(cs);
	  return NULL;
	}
      input = tirage_curveset_add_input(cs, iname);
      if (!input)
	{
	  ERR("too many inputs");
	  tirage_curveset_free(cs);
	  return NULL;
	}
      for (ink = in->first; ink; ink = ink->next)
	{
	  int idx = ink->key ? slot_index(head, ink->key) : -1;
	  stp_curve_t *cv;
	  char what[96];
	  if (idx < 0)
	    {
	      ERR("input %s: ink \"%s\" is not on %s (%s)", iname, ink->key ? ink->key : "?",
		  file_driver, head->qtr_header);
	      tirage_curveset_free(cs);
	      return NULL;
	    }
	  if (tirage_input_find_slot(input, head->slots[idx].name))
	    {
	      ERR("input %s: ink \"%s\" given twice", iname, ink->key);
	      tirage_curveset_free(cs);
	      return NULL;
	    }
	  snprintf(what, sizeof what, "inputs.%s.%s", iname, ink->key);
	  cv = curve_from_array(ink, what, err, errlen);
	  if (!cv)
	    {
	      tirage_curveset_free(cs);
	      return NULL;
	    }
	  {
	    const tirage_channel_t *chn = tirage_curveset_find_channel(cs, head->slots[idx].name);
	    if (!chn && cs->n_channels > 0)
	      {
		ERR("input %s uses slot %s, which the channels block does not describe", iname, ink->key);
		stp_curve_destroy(cv);
		tirage_curveset_free(cs);
		return NULL;
	      }
	    tirage_input_add_slot(input, head->slots[idx].name, cv, chn ? chn->darkness : 1.0);
	  }
	  stp_curve_destroy(cv);
	}
    }
  if (strcmp(mode, "cmyk") == 0)
    {
      static const char *const need[4] = { "Black", "Cyan", "Magenta", "Yellow" };
      int i;
      for (i = 0; i < 4; i++)
	if (!tirage_curveset_find_input(cs, need[i]))
	  {
	    ERR("a cmyk profile needs the %s input", need[i]);
	    tirage_curveset_free(cs);
	    return NULL;
	  }
    }
  return cs;
}

/* ---- version 1 ---------------------------------------------------------- */

static tirage_curveset_t *
load_v1(const tirage_json_t *root, const char *driver, const char *name_hint,
	char *err, size_t errlen)
{
  const tirage_json_t *curves = tirage_json_get(root, "quadCurves");
  const tirage_json_t *inks = tirage_json_get(root, "inkList");
  const tirage_json_t *c, *k;
  const char *pname = tirage_json_get_string(root, "profileName");
  const tirage_head_t *head;
  tirage_curveset_t *cs;
  tirage_input_t *input;
  char name[48], list[512] = "", base[256];
  size_t i;

  if (!driver)
    {
      ERR("a version 1 TirageChrome profile names no printer; give the queue's driver");
      return NULL;
    }
  if (!curves || curves->type != TIRAGE_JSON_ARRAY || curves->count == 0)
    {
      ERR("version 1 file without quadCurves (a correction-only preset is not a printable profile)");
      return NULL;
    }
  if (!inks || inks->type != TIRAGE_JSON_ARRAY || inks->count != curves->count)
    {
      ERR("inkList (%lu) and quadCurves (%lu) disagree", (unsigned long) (inks ? inks->count : 0),
	  (unsigned long) curves->count);
      return NULL;
    }
  for (k = inks->first; k; k = k->next)
    {
      char ab[16];
      if (k->type != TIRAGE_JSON_STRING || !abbrev_from_marker(k->string, ab, sizeof ab))
	{
	  ERR("inkList entry is not an ink name");
	  return NULL;
	}
      if (strlen(list) + strlen(ab) + 2 < sizeof list)
	{
	  if (*list)
	    strcat(list, ",");
	  strcat(list, ab);
	}
    }
  head = tirage_quad_pick_head(driver, list, err, errlen);
  if (!head)
    return NULL;
  /* Name: profileName without its extension, else the file name. */
  snprintf(base, sizeof base, "%s", (pname && *pname) ? pname : (name_hint ? name_hint : "Profile"));
  {
    char *dot = strrchr(base, '.');
    if (dot && dot != base && strlen(dot) <= 5)
      *dot = '\0';
  }
  tirage_curveset_sanitize_name(base, name, sizeof name);
  cs = tirage_curveset_create(name, driver, head->channels);
  cs->version = 1;
  cs->inkset = stp_strdup(head->inkset);
  cs->mode = stp_strdup("grayscale");
  cs->calibrated = 0;
  set_meta(cs, root);
  cs->source_format = stp_strdup("tirage-chrome-profile-v1");
  input = tirage_curveset_add_input(cs, "Gray");
  for (i = 0, c = curves->first, k = inks->first; c && k; c = c->next, k = k->next, i++)
    {
      char ab[16], what[64];
      int idx;
      stp_curve_t *cv;
      abbrev_from_marker(k->string, ab, sizeof ab);
      idx = slot_index(head, ab);
      if (idx < 0)
	{
	  ERR("ink \"%s\" is not on %s", ab, driver);
	  tirage_curveset_free(cs);
	  return NULL;
	}
      snprintf(what, sizeof what, "quadCurves[%lu] (%s)", (unsigned long) i, ab);
      cv = curve_from_array(c, what, err, errlen);
      if (!cv)
	{
	  tirage_curveset_free(cs);
	  return NULL;
	}
      tirage_input_add_slot(input, head->slots[idx].name, cv, 1.0);
      stp_curve_destroy(cv);
    }
  return cs;
}

/* ---- entry points ------------------------------------------------------- */

tirage_curveset_t *
tirage_curveset_from_tcp_string(const char *json, const char *driver, const char *name_hint,
				char *err, size_t errlen)
{
  tirage_json_t *root = tirage_json_parse(json, err, errlen);
  tirage_curveset_t *cs;
  double version = 1;
  if (!root)
    return NULL;
  if (root->type != TIRAGE_JSON_OBJECT)
    {
      ERR("the profile is not a JSON object");
      tirage_json_free(root);
      return NULL;
    }
  tirage_json_get_number(root, "version", &version);
  if (tirage_json_get(root, "inputs") || version >= 2)
    cs = load_v2(root, driver, name_hint, err, errlen);
  else
    cs = load_v1(root, driver, name_hint, err, errlen);
  tirage_json_free(root);
  return cs;
}

tirage_curveset_t *
tirage_curveset_from_tcp_file(const char *path, const char *driver, char *err, size_t errlen)
{
  FILE *fp = fopen(path, "rb");
  char *buf;
  long len;
  tirage_curveset_t *cs;
  const char *base;
  char hint[256];
  if (!fp)
    {
      ERR("cannot open %s", path);
      return NULL;
    }
  fseek(fp, 0, SEEK_END);
  len = ftell(fp);
  fseek(fp, 0, SEEK_SET);
  if (len < 0 || len > 64L * 1024 * 1024)
    {
      fclose(fp);
      ERR("%s: unreasonable size", path);
      return NULL;
    }
  buf = malloc((size_t) len + 1);
  if (!buf || fread(buf, 1, (size_t) len, fp) != (size_t) len)
    {
      fclose(fp);
      free(buf);
      ERR("cannot read %s", path);
      return NULL;
    }
  fclose(fp);
  buf[len] = '\0';
  base = strrchr(path, '/');
  base = base ? base + 1 : path;
  snprintf(hint, sizeof hint, "%s", base);
  {
    char *dot = strrchr(hint, '.');
    if (dot && dot != hint)
      *dot = '\0';
  }
  cs = tirage_curveset_from_tcp_string(buf, driver, hint, err, errlen);
  free(buf);
  return cs;
}
