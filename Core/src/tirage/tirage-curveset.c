/*
 * tirage-curveset.c — load, validate and write .tiragecurves packages.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <tirage/tirage-curveset.h>
#include <gutenprint/mxml.h>
#include <gutenprint/xml.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>
#include <dirent.h>
#include <errno.h>
#include <sys/stat.h>
#include <ctype.h>
#include <ctype.h>
#include <math.h>

#define ERR(...) do { if (err && errlen) snprintf(err, errlen, __VA_ARGS__); } while (0)

static char *
xstrdup(const char *s)
{
  return s ? stp_strdup(s) : NULL;
}

static char *
attr_dup(stp_mxml_node_t *node, const char *name)
{
  const char *v = stp_mxmlElementGetAttr(node, name);
  return v ? stp_strdup(v) : NULL;
}

static int
attr_int(stp_mxml_node_t *node, const char *name, int deflt)
{
  const char *v = stp_mxmlElementGetAttr(node, name);
  return v ? (int) strtol(v, NULL, 10) : deflt;
}

static double
attr_double(stp_mxml_node_t *node, const char *name, double deflt)
{
  const char *v = stp_mxmlElementGetAttr(node, name);
  return v ? stp_xmlstrtod(v) : deflt;
}

/* Concatenate the text children of an element with single spaces. */
static char *
element_text(stp_mxml_node_t *node)
{
  size_t len = 0, cap = 256;
  char *out = stp_malloc(cap);
  stp_mxml_node_t *c;
  out[0] = '\0';
  for (c = node ? node->child : NULL; c; c = c->next)
    {
      const char *s = NULL;
      if (c->type == STP_MXML_TEXT)
	s = c->value.text.string;
      else if (c->type == STP_MXML_OPAQUE)
	s = c->value.opaque;
      if (!s || !*s)
	continue;
      if (len + strlen(s) + 2 > cap)
	{
	  cap = (len + strlen(s) + 2) * 2;
	  out = stp_realloc(out, cap);
	}
      if (len)
	out[len++] = ' ';
      strcpy(out + len, s);
      len += strlen(s);
    }
  return out;
}

static stp_mxml_node_t *
child_element(stp_mxml_node_t *node, const char *name)
{
  stp_mxml_node_t *c;
  for (c = node ? node->child : NULL; c; c = c->next)
    if (c->type == STP_MXML_ELEMENT && strcmp(c->value.element.name, name) == 0)
      return c;
  return NULL;
}

static int
is_element(stp_mxml_node_t *c, const char *name)
{
  return c && c->type == STP_MXML_ELEMENT && strcmp(c->value.element.name, name) == 0;
}

int
tirage_curveset_name_valid(const char *name)
{
  size_t i, n;
  if (!name || !*name)
    return 0;
  n = strlen(name);
  if (n > 40 || !isalpha((unsigned char) name[0]))
    return 0;
  for (i = 0; i < n; i++)
    if (!isalnum((unsigned char) name[i]) && name[i] != '_' && name[i] != '-')
      return 0;
  return 1;
}

/* Number of value tokens under <sequence>: mxml (no callback) splits the
   text into one TEXT node per whitespace-separated token. */
static long
sequence_token_count(stp_mxml_node_t *seq)
{
  long n = 0;
  stp_mxml_node_t *c;
  for (c = seq ? seq->child : NULL; c; c = c->next)
    {
      if (c->type == STP_MXML_TEXT && c->value.text.string && *c->value.text.string)
	n++;
      else if (c->type == STP_MXML_OPAQUE && c->value.opaque)
	{
	  const char *p = c->value.opaque;
	  while (*p)
	    {
	      while (*p && isspace((unsigned char) *p)) p++;
	      if (*p) n++;
	      while (*p && !isspace((unsigned char) *p)) p++;
	    }
	}
    }
  return n;
}

static int darkness_seen;   /* set by parse_slot when a slot carries darkness= */

static int
parse_slot(stp_mxml_node_t *slot, tirage_input_t *in, char *err, size_t errlen)
{
  const char *name = stp_mxmlElementGetAttr(slot, "name");
  stp_mxml_node_t *curve_node, *seq;
  stp_curve_t *curve;
  double lo, hi;
  const char *count_attr;
  int k;

  if (!name || !*name)
    {
      ERR("input %s: <slot> without a name", in->name);
      return -1;
    }
  for (k = 0; k < in->n_slots; k++)
    if (strcmp(in->slots[k].name, name) == 0)
      {
	ERR("input %s: slot %s listed twice", in->name, name);
	return -1;
      }
  if (in->n_slots >= TIRAGE_MAX_SLOTS)
    {
      ERR("input %s: more than %d slots", in->name, TIRAGE_MAX_SLOTS);
      return -1;
    }
  curve_node = child_element(slot, "curve");
  if (!curve_node)
    {
      ERR("input %s slot %s: no <curve>", in->name, name);
      return -1;
    }
  seq = child_element(curve_node, "sequence");
  count_attr = seq ? stp_mxmlElementGetAttr(seq, "count") : NULL;
  if (!seq || !count_attr)
    {
      ERR("input %s slot %s: <curve> without <sequence count=...>", in->name, name);
      return -1;
    }
  if (strtol(count_attr, NULL, 10) != sequence_token_count(seq))
    {
      ERR("input %s slot %s: sequence count=%s but %ld values present",
	  in->name, name, count_attr, sequence_token_count(seq));
      return -1;
    }
  curve = stp_curve_create_from_xmltree(curve_node);
  if (!curve)
    {
      ERR("input %s slot %s: curve did not parse", in->name, name);
      return -1;
    }
  stp_curve_get_bounds(curve, &lo, &hi);
  if (lo != 0.0 || hi != TIRAGE_CURVE_MAX)
    {
      ERR("input %s slot %s: curve bounds must be 0..65535 (got %g..%g)",
	  in->name, name, lo, hi);
      stp_curve_destroy(curve);
      return -1;
    }
  in->slots[in->n_slots].name = stp_strdup(name);
  in->slots[in->n_slots].darkness = attr_double(slot, "darkness", 1.0);
  if (stp_mxmlElementGetAttr(slot, "darkness"))
    darkness_seen = 1;
  in->slots[in->n_slots].curve = curve;
  in->n_slots++;
  return 0;
}

static tirage_curveset_t *
parse_doc(stp_mxml_node_t *doc, char *err, size_t errlen)
{
  darkness_seen = 0;
  stp_mxml_node_t *root = NULL, *c, *printer, *cal, *meta;
  tirage_curveset_t *cs;
  int roots = 0;

  /* mxml (loaded with a NULL top) returns the first node parsed as the
     document: with a declaration that is the <?xml ...?> element and the
     real root element(s) are its children; without one, the first element
     itself comes back, which we reject. */
  if (!doc || doc->type != STP_MXML_ELEMENT || doc->value.element.name[0] != '?')
    {
      ERR("missing <?xml ...?> declaration");
      return NULL;
    }
  for (c = doc->child; c; c = c->next)
    {
      if (c->type != STP_MXML_ELEMENT)
	continue;
      if (c->value.element.name[0] == '?' || c->value.element.name[0] == '!')
	continue;
      roots++;
      if (!root)
	root = c;
    }
  if (roots != 1)
    {
      ERR("expected exactly one root element, found %d", roots);
      return NULL;
    }
  if (!is_element(root, "tirageCurveSet"))
    {
      ERR("root element is <%s>, expected <tirageCurveSet>", root->value.element.name);
      return NULL;
    }
  if (attr_int(root, "version", 0) != 1)
    {
      ERR("unsupported version %d (expected 1)", attr_int(root, "version", 0));
      return NULL;
    }
  cs = stp_zalloc(sizeof(tirage_curveset_t));
  cs->version = 1;
  cs->ink_type = -1;
  cs->name = attr_dup(root, "name");
  if (!tirage_curveset_name_valid(cs->name))
    {
      ERR("invalid curve set name \"%s\"", cs->name ? cs->name : "");
      tirage_curveset_free(cs);
      return NULL;
    }
  printer = child_element(root, "printer");
  if (!printer)
    {
      ERR("missing <printer>");
      tirage_curveset_free(cs);
      return NULL;
    }
  cs->driver = attr_dup(printer, "driver");
  cs->inkset = attr_dup(printer, "inkset");
  cs->raw_channels = attr_int(printer, "rawChannels", 0);
  if (child_element(printer, "slotOrder"))
    cs->slot_order = element_text(child_element(printer, "slotOrder"));
  if (!cs->driver || cs->raw_channels <= 0)
    {
      ERR("<printer> needs driver and rawChannels attributes");
      tirage_curveset_free(cs);
      return NULL;
    }
  cal = child_element(root, "calibration");
  if (cal)
    {
      const char *b;
      cs->resolution = attr_dup(cal, "resolution");
      cs->bits = attr_int(cal, "bits", 0);
      cs->ink_type = attr_int(cal, "inkType", -1);
      cs->drop_sizes = attr_dup(cal, "dropSizes");
      cs->black_position = attr_dup(cal, "blackPosition");
      cs->media_type = attr_dup(cal, "mediaType");
      cs->input_slot = attr_dup(cal, "inputSlot");
      cs->dither = attr_dup(cal, "dither");
      cs->direction = attr_dup(cal, "direction");
      b = stp_mxmlElementGetAttr(cal, "calibrated");
      cs->calibrated = b && (strcmp(b, "true") == 0 || strcmp(b, "1") == 0);
    }
  meta = child_element(root, "meta");
  if (meta)
    {
      cs->ink_set_label = attr_dup(meta, "inkSetLabel");
      cs->source = attr_dup(meta, "source");
      cs->source_format = attr_dup(meta, "sourceFormat");
      cs->generator = attr_dup(meta, "generator");
      cs->created = attr_dup(meta, "created");
      if (child_element(meta, "notes"))
	cs->notes = element_text(child_element(meta, "notes"));
    }
  for (c = root->child; c; c = c->next)
    {
      stp_mxml_node_t *s;
      tirage_input_t *in;
      const char *iname;
      int k;
      if (!is_element(c, "input"))
	continue;
      iname = stp_mxmlElementGetAttr(c, "name");
      if (!iname || !*iname)
	{
	  ERR("<input> without a name");
	  tirage_curveset_free(cs);
	  return NULL;
	}
      for (k = 0; k < cs->n_inputs; k++)
	if (strcmp(cs->inputs[k].name, iname) == 0)
	  {
	    ERR("input %s listed twice", iname);
	    tirage_curveset_free(cs);
	    return NULL;
	  }
      if (cs->n_inputs >= TIRAGE_MAX_INPUTS)
	{
	  ERR("more than %d inputs", TIRAGE_MAX_INPUTS);
	  tirage_curveset_free(cs);
	  return NULL;
	}
      in = &cs->inputs[cs->n_inputs++];
      in->name = stp_strdup(iname);
      for (s = c->child; s; s = s->next)
	{
	  if (!is_element(s, "slot"))
	    continue;
	  if (parse_slot(s, in, err, errlen) < 0)
	    {
	      tirage_curveset_free(cs);
	      return NULL;
	    }
	}
      if (in->n_slots == 0)
	{
	  ERR("input %s has no slots", iname);
	  tirage_curveset_free(cs);
	  return NULL;
	}
    }
  if (cs->n_inputs == 0)
    {
      ERR("no <input> elements");
      tirage_curveset_free(cs);
      return NULL;
    }
  cs->darkness_known = darkness_seen;
  return cs;
}

tirage_curveset_t *
tirage_curveset_load_string(const char *xml, char *err, size_t errlen)
{
  stp_mxml_node_t *doc;
  tirage_curveset_t *cs;
  if (!xml)
    {
      ERR("no data");
      return NULL;
    }
  stp_xml_init();
  doc = stp_mxmlLoadString(NULL, xml, STP_MXML_NO_CALLBACK);
  if (!doc)
    {
      stp_xml_exit();
      ERR("XML did not parse");
      return NULL;
    }
  cs = parse_doc(doc, err, errlen);
  stp_mxmlDelete(doc);
  stp_xml_exit();
  return cs;
}

static tirage_curveset_t *
load_xml(const char *path, char *err, size_t errlen)
{
  FILE *fp;
  stp_mxml_node_t *doc;
  tirage_curveset_t *cs;
  if (!path || !(fp = fopen(path, "r")))
    {
      ERR("cannot open %s", path ? path : "(null)");
      return NULL;
    }
  stp_xml_init();
  doc = stp_mxmlLoadFile(NULL, fp, STP_MXML_NO_CALLBACK);
  fclose(fp);
  if (!doc)
    {
      stp_xml_exit();
      ERR("%s: XML did not parse", path);
      return NULL;
    }
  cs = parse_doc(doc, err, errlen);
  stp_mxmlDelete(doc);
  stp_xml_exit();
  return cs;
}

const char *const tirage_profile_extensions[] = { ".tcp", ".tiragecurves", ".quad", NULL };
const char *const tirage_ink_roles[] = { "black", "cyan", "magenta", "yellow", "red", "blue",
					  "orange", "green", "violet", "gloss", NULL };

const tirage_channel_t *
tirage_curveset_find_channel(const tirage_curveset_t *cs, const char *slot)
{
  int i;
  if (!cs || !slot)
    return NULL;
  for (i = 0; i < cs->n_channels; i++)
    if (cs->channels[i].slot && strcmp(cs->channels[i].slot, slot) == 0)
      return &cs->channels[i];
  return NULL;
}

static int
has_ext(const char *path, const char *ext)
{
  size_t n = strlen(path), m = strlen(ext);
  return n > m && strcasecmp(path + n - m, ext) == 0;
}

int
tirage_profile_basename(const char *filename, char *out, size_t outlen)
{
  int i;
  if (!filename)
    return 0;
  for (i = 0; tirage_profile_extensions[i]; i++)
    if (has_ext(filename, tirage_profile_extensions[i]))
      {
	size_t n = strlen(filename) - strlen(tirage_profile_extensions[i]);
	if (n == 0 || n >= outlen)
	  return 0;
	memcpy(out, filename, n);
	out[n] = '\0';
	return i + 1;
      }
  return 0;
}

int
tirage_profile_locate(const char *dir, const char *name, char *path, size_t pathlen)
{
  int i;
  DIR *d;
  struct dirent *e;
  /* The first matching file this process cannot read: reported (-2) only
     when no readable match exists, so the error can say "permissions"
     instead of "no profile" (a file dropped in by hand keeps the
     owner-only permissions it was saved with). */
  char unreadable[1024] = "";
  for (i = 0; tirage_profile_extensions[i]; i++)
    {
      snprintf(path, pathlen, "%s/%s%s", dir, name, tirage_profile_extensions[i]);
      if (access(path, R_OK) == 0)
	return 0;
      if (!*unreadable && access(path, F_OK) == 0)
	snprintf(unreadable, sizeof unreadable, "%s", path);
    }
  /* A file dropped in by hand may carry spaces or other characters the
     PPD keyword cannot: match on the sanitized base name, in extension
     order. */
  for (i = 0; tirage_profile_extensions[i]; i++)
    {
      d = opendir(dir);
      while (d && (e = readdir(d)) != NULL)
	{
	  char base[256], clean[48];
	  if (tirage_profile_basename(e->d_name, base, sizeof base) != i + 1)
	    continue;
	  tirage_curveset_sanitize_name(base, clean, sizeof clean);
	  if (strcmp(clean, name) == 0)
	    {
	      snprintf(path, pathlen, "%s/%s", dir, e->d_name);
	      if (access(path, R_OK) == 0)
		{
		  closedir(d);
		  return 0;
		}
	      if (!*unreadable)
		snprintf(unreadable, sizeof unreadable, "%s", path);
	    }
	}
      if (d)
	closedir(d);
    }
  if (*unreadable)
    {
      snprintf(path, pathlen, "%s", unreadable);
      return -2;
    }
  return -1;
}

int
tirage_profiles_make_readable(const char *dir, FILE *report)
{
  DIR *d = opendir(dir);
  struct dirent *e;
  int changed = 0;
  if (!d)
    return -1;
  while ((e = readdir(d)) != NULL)
    {
      char path[1024], base[256];
      struct stat st;
      if (e->d_name[0] == '.' || !tirage_profile_basename(e->d_name, base, sizeof base))
	continue;
      snprintf(path, sizeof path, "%s/%s", dir, e->d_name);
      /* lstat, and regular files only: a link is left alone, so nothing
         outside the folder ever changes. Only read bits are added. */
      if (lstat(path, &st) != 0 || !S_ISREG(st.st_mode) || (st.st_mode & 0444) == 0444)
	continue;
      if (chmod(path, (st.st_mode & 07777) | 0444) == 0)
	{
	  changed++;
	  if (report)
	    fprintf(report, "made %s readable by the print system\n", path);
	}
      else if (report)
	fprintf(report, "TirageRIP: cannot make %s readable: %s\n", path, strerror(errno));
    }
  closedir(d);
  return changed;
}

void
tirage_curveset_sanitize_name(const char *base, char *out, size_t outlen)
{
  size_t n = 0;
  const char *s = base ? base : "";
  if (outlen == 0)
    return;
  if (!isalpha((unsigned char) *s))
    {
      if (n < outlen - 1)
	out[n++] = 'P';
    }
  for (; *s && n < outlen - 1 && n < 40; s++)
    out[n++] = (isalnum((unsigned char) *s) || *s == '-' || *s == '_') ? *s : '_';
  out[n] = '\0';
}

const char *
tirage_curveset_mode(tirage_curveset_t *cs)
{
  const char *mode = "grayscale";
  int i;
  if (!cs)
    return mode;
  for (i = 0; i < cs->n_inputs; i++)
    if (cs->inputs[i].name && strcmp(cs->inputs[i].name, "Gray") != 0)
      mode = "cmyk";
  if (!cs->mode || strcmp(cs->mode, mode) != 0)
    {
      stp_free(cs->mode);
      cs->mode = stp_strdup(mode);
    }
  return cs->mode;
}

tirage_curveset_t *
tirage_curveset_load_for(const char *path, const char *driver, char *err, size_t errlen)
{
  tirage_curveset_t *cs;
  if (!path)
    {
      ERR("no profile path");
      return NULL;
    }
  if (has_ext(path, ".tcp"))
    cs = tirage_curveset_from_tcp_file(path, driver, err, errlen);
  else if (has_ext(path, ".quad"))
    {
      const char *base = strrchr(path, '/');
      char stem[256], name[48];
      char *dot;
      base = base ? base + 1 : path;
      snprintf(stem, sizeof stem, "%s", base);
      dot = strrchr(stem, '.');
      if (dot && dot != stem)
	*dot = '\0';
      tirage_curveset_sanitize_name(stem, name, sizeof name);
      if (!driver)
	{
	  ERR("%s: a .quad names no printer; give the queue's driver", path);
	  return NULL;
	}
      cs = tirage_curveset_from_quad_file(path, driver, name, err, errlen);
    }
  else
    cs = load_xml(path, err, errlen);
  if (cs)
    tirage_curveset_mode(cs);
  return cs;
}

tirage_curveset_t *
tirage_curveset_load_checked(const char *path, const char *driver, char *err, size_t errlen)
{
  tirage_curveset_t *cs = tirage_curveset_load_for(path, driver, err, errlen);
  const tirage_head_t *head;
  if (!cs || !driver)
    return cs;
  /* A .tcp or .quad is built for the driver's head as it loads; this is
     what catches a .tiragecurves made for another printer. */
  if (strcmp(cs->driver, driver) != 0)
    ERR("made for %s, this queue is %s", cs->driver, driver);
  else if (!(head = tirage_head_find(driver, cs->raw_channels)))
    ERR("%s has no %d-channel raw inkset", driver, cs->raw_channels);
  else if (tirage_curveset_validate(cs, head, err, errlen) == 0)
    return cs;
  tirage_curveset_free(cs);
  return NULL;
}

tirage_curveset_t *
tirage_curveset_load(const char *path, char *err, size_t errlen)
{
  return tirage_curveset_load_for(path, NULL, err, errlen);
}

int
tirage_curveset_validate(const tirage_curveset_t *cs, const tirage_head_t *head,
			 char *err, size_t errlen)
{
  int i, j;
  if (!cs || !head)
    {
      ERR("no curve set or head");
      return -1;
    }
  if (strcmp(cs->driver, head->driver) != 0)
    {
      ERR("curve set is for %s, head is %s", cs->driver, head->driver);
      return -1;
    }
  if (cs->raw_channels != head->channels)
    {
      ERR("curve set has rawChannels=%d, head %s/%s has %d",
	  cs->raw_channels, head->driver, head->inkset, head->channels);
      return -1;
    }
  if (cs->inkset && strcmp(cs->inkset, head->inkset) != 0)
    {
      ERR("curve set inkset %s does not match head inkset %s", cs->inkset, head->inkset);
      return -1;
    }
  for (i = 0; i < cs->n_inputs; i++)
    for (j = 0; j < cs->inputs[i].n_slots; j++)
      if (tirage_head_slot_index(head, cs->inputs[i].slots[j].name) < 0)
	{
	  ERR("input %s: slot %s is not a slot of %s (%s)", cs->inputs[i].name,
	      cs->inputs[i].slots[j].name, head->driver, head->qtr_header);
	  return -1;
	}
  return 0;
}

tirage_curveset_t *
tirage_curveset_create(const char *name, const char *driver, int raw_channels)
{
  tirage_curveset_t *cs = stp_zalloc(sizeof(tirage_curveset_t));
  cs->version = 1;
  cs->ink_type = -1;
  cs->name = xstrdup(name);
  cs->driver = xstrdup(driver);
  cs->raw_channels = raw_channels;
  return cs;
}

tirage_input_t *
tirage_curveset_add_input(tirage_curveset_t *cs, const char *name)
{
  tirage_input_t *in;
  if (!cs || cs->n_inputs >= TIRAGE_MAX_INPUTS)
    return NULL;
  in = &cs->inputs[cs->n_inputs++];
  memset(in, 0, sizeof(*in));
  in->name = xstrdup(name);
  return in;
}

int
tirage_input_add_slot(tirage_input_t *in, const char *slot, const stp_curve_t *curve,
		      double darkness)
{
  if (!in || !slot || !curve || in->n_slots >= TIRAGE_MAX_SLOTS)
    return -1;
  in->slots[in->n_slots].name = stp_strdup(slot);
  in->slots[in->n_slots].darkness = darkness;
  in->slots[in->n_slots].curve = stp_curve_create_copy(curve);
  in->n_slots++;
  return 0;
}

stp_curve_t *
tirage_curve_from_values(const double *values, size_t count)
{
  stp_curve_t *c = stp_curve_create(STP_CURVE_WRAP_NONE);
  stp_curve_set_interpolation_type(c, STP_CURVE_TYPE_LINEAR);
  stp_curve_set_bounds(c, 0.0, TIRAGE_CURVE_MAX);
  if (!stp_curve_set_data(c, count, values))
    {
      stp_curve_destroy(c);
      return NULL;
    }
  return c;
}

static void
write_escaped(FILE *fp, const char *s)
{
  for (; s && *s; s++)
    switch (*s)
      {
      case '&': fputs("&amp;", fp); break;
      case '<': fputs("&lt;", fp); break;
      case '>': fputs("&gt;", fp); break;
      case '"': fputs("&quot;", fp); break;
      default: fputc(*s, fp);
      }
}

static void
write_attr(FILE *fp, const char *name, const char *value)
{
  if (!value)
    return;
  fprintf(fp, " %s=\"", name);
  write_escaped(fp, value);
  fputc('"', fp);
}

int
tirage_curveset_write(const tirage_curveset_t *cs, FILE *fp)
{
  int i, j;
  char buf[32];
  if (!cs || !fp)
    return -1;
  fputs("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n", fp);
  fputs("<tirageCurveSet version=\"1\"", fp);
  write_attr(fp, "name", cs->name);
  fputs(">\n <printer", fp);
  write_attr(fp, "driver", cs->driver);
  write_attr(fp, "inkset", cs->inkset);
  snprintf(buf, sizeof buf, "%d", cs->raw_channels);
  write_attr(fp, "rawChannels", buf);
  if (cs->slot_order)
    {
      fputs(">\n  <slotOrder>", fp);
      write_escaped(fp, cs->slot_order);
      fputs("</slotOrder>\n </printer>\n", fp);
    }
  else
    fputs("/>\n", fp);
  fputs(" <calibration", fp);
  write_attr(fp, "resolution", cs->resolution);
  if (cs->bits > 0)
    {
      snprintf(buf, sizeof buf, "%d", cs->bits);
      write_attr(fp, "bits", buf);
    }
  if (cs->ink_type >= 0)
    {
      snprintf(buf, sizeof buf, "%d", cs->ink_type);
      write_attr(fp, "inkType", buf);
    }
  write_attr(fp, "dropSizes", cs->drop_sizes);
  write_attr(fp, "blackPosition", cs->black_position);
  write_attr(fp, "mediaType", cs->media_type);
  write_attr(fp, "inputSlot", cs->input_slot);
  write_attr(fp, "dither", cs->dither);
  write_attr(fp, "direction", cs->direction);
  write_attr(fp, "calibrated", cs->calibrated ? "true" : "false");
  fputs("/>\n <meta", fp);
  write_attr(fp, "inkSetLabel", cs->ink_set_label);
  write_attr(fp, "source", cs->source);
  write_attr(fp, "sourceFormat", cs->source_format);
  write_attr(fp, "generator", cs->generator);
  write_attr(fp, "created", cs->created);
  if (cs->notes && *cs->notes)
    {
      fputs(">\n  <notes>", fp);
      write_escaped(fp, cs->notes);
      fputs("</notes>\n </meta>\n", fp);
    }
  else
    fputs("/>\n", fp);
  for (i = 0; i < cs->n_inputs; i++)
    {
      const tirage_input_t *in = &cs->inputs[i];
      fputs(" <input", fp);
      write_attr(fp, "name", in->name);
      fputs(">\n", fp);
      for (j = 0; j < in->n_slots; j++)
	{
	  const tirage_slot_curve_t *sc = &in->slots[j];
	  size_t n, k;
	  const double *d = stp_curve_get_data(sc->curve, &n);
	  fputs("  <slot", fp);
	  write_attr(fp, "name", sc->name);
	  snprintf(buf, sizeof buf, "%g", sc->darkness);
	  write_attr(fp, "darkness", buf);
	  fprintf(fp, ">\n   <curve wrap=\"nowrap\" type=\"%s\" gamma=\"0\">\n",
		  stp_curve_get_interpolation_type(sc->curve) == STP_CURVE_TYPE_SPLINE ?
		  "spline" : "linear");
	  fprintf(fp, "    <sequence count=\"%lu\" lower-bound=\"0\" upper-bound=\"65535\">\n",
		  (unsigned long) n);
	  for (k = 0; k < n; k++)
	    fprintf(fp, "%s%.0f", (k % 16) ? " " : (k ? "\n" : ""), floor(d[k] + 0.5));
	  fputs("\n    </sequence>\n   </curve>\n  </slot>\n", fp);
	}
      fputs(" </input>\n", fp);
    }
  fputs("</tirageCurveSet>\n", fp);
  return ferror(fp) ? -1 : 0;
}

int
tirage_curveset_write_file(const tirage_curveset_t *cs, const char *path)
{
  FILE *fp = fopen(path, "w");
  int rc;
  if (!fp)
    return -1;
  rc = tirage_curveset_write(cs, fp);
  if (fclose(fp) != 0)
    rc = -1;
  return rc;
}

void
tirage_curveset_free(tirage_curveset_t *cs)
{
  int i, j;
  if (!cs)
    return;
  for (i = 0; i < cs->n_inputs; i++)
    {
      for (j = 0; j < cs->inputs[i].n_slots; j++)
	{
	  stp_free(cs->inputs[i].slots[j].name);
	  if (cs->inputs[i].slots[j].curve)
	    stp_curve_destroy(cs->inputs[i].slots[j].curve);
	}
      stp_free(cs->inputs[i].name);
    }
  {
    int c;
    for (c = 0; c < cs->n_channels; c++)
      {
	stp_free(cs->channels[c].slot);
	stp_free(cs->channels[c].ink);
      }
  }
  stp_free(cs->mode);
  stp_free(cs->name); stp_free(cs->driver); stp_free(cs->inkset); stp_free(cs->slot_order);
  stp_free(cs->resolution); stp_free(cs->drop_sizes); stp_free(cs->black_position);
  stp_free(cs->media_type); stp_free(cs->input_slot); stp_free(cs->dither);
  stp_free(cs->direction); stp_free(cs->ink_set_label); stp_free(cs->source);
  stp_free(cs->source_format); stp_free(cs->generator); stp_free(cs->created);
  stp_free(cs->notes);
  stp_free(cs);
}

const tirage_input_t *
tirage_curveset_find_input(const tirage_curveset_t *cs, const char *name)
{
  int i;
  for (i = 0; cs && name && i < cs->n_inputs; i++)
    if (strcmp(cs->inputs[i].name, name) == 0)
      return &cs->inputs[i];
  return NULL;
}

const tirage_slot_curve_t *
tirage_input_find_slot(const tirage_input_t *in, const char *slot)
{
  int j;
  for (j = 0; in && slot && j < in->n_slots; j++)
    if (strcmp(in->slots[j].name, slot) == 0)
      return &in->slots[j];
  return NULL;
}
