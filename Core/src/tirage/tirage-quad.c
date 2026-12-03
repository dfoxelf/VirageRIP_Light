/*
 * tirage-quad.c — import QuadToneRIP .quad files and legacy per-slot curve
 * directories into curve sets. Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <tirage/tirage-curveset.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <dirent.h>
#include <sys/stat.h>

#define ERR(...) do { if (err && errlen) snprintf(err, errlen, __VA_ARGS__); } while (0)
#define QUAD_POINTS 256

static char *
read_file(const char *path)
{
  FILE *fp = fopen(path, "rb");
  long n;
  char *buf;
  if (!fp)
    return NULL;
  fseek(fp, 0, SEEK_END);
  n = ftell(fp);
  fseek(fp, 0, SEEK_SET);
  if (n < 0)
    {
      fclose(fp);
      return NULL;
    }
  buf = stp_malloc((size_t) n + 1);
  if (fread(buf, 1, (size_t) n, fp) != (size_t) n)
    {
      fclose(fp);
      stp_free(buf);
      return NULL;
    }
  fclose(fp);
  buf[n] = '\0';
  return buf;
}

static void
rstrip(char *s)
{
  size_t n = strlen(s);
  while (n && (s[n - 1] == '\n' || s[n - 1] == '\r' || s[n - 1] == ' ' || s[n - 1] == '\t'))
    s[--n] = '\0';
}

/* "# LLK Curve" -> "LLK" (also accepts "LLK Curve", "# LLK curve"): returns 1
   with the code in abbr. QuadToneRIP reads curve blocks by position, so its
   tools may also write "# Curve 3" for the third channel of the header:
   returns 2 with the 1-based position in *pos. 0 for any other line. */
static int
curve_marker(const char *line, char *abbr, size_t n, int *pos)
{
  const char *p = line;
  size_t i = 0;
  while (*p == '#' || *p == ' ' || *p == '\t')
    p++;
  while (*p && !isspace((unsigned char) *p) && i < n - 1)
    abbr[i++] = *p++;
  abbr[i] = '\0';
  if (!i)
    return 0;
  while (*p && isspace((unsigned char) *p))
    p++;
  if (strncasecmp(p, "curve", 5) == 0)
    return 1;
  if (strcasecmp(abbr, "curve") == 0 && isdigit((unsigned char) *p))
    {
      *pos = atoi(p);
      return 2;
    }
  return 0;
}

/* The pos-th (1-based) code of a header list such as "K,C,M,Y,LC,LM,LK,LLK". */
static int
nth_code(const char *list, int pos, char *out, size_t n)
{
  const char *p = list;
  int k = 0;
  while (*p)
    {
      size_t l;
      p += strspn(p, ", \t\r\n\f\v");
      if (!*p)
	break;
      l = strcspn(p, ", \t\r\n\f\v");
      if (++k == pos)
	{
	  if (l >= n)
	    l = n - 1;
	  memcpy(out, p, l);
	  out[l] = '\0';
	  return 1;
	}
      p += l;
    }
  return 0;
}

const tirage_head_t *
tirage_quad_pick_head(const char *driver, const char *list, char *err, size_t errlen)
{
  const tirage_head_t *h = tirage_head_find_by_qtr(driver, list);
  int i, best_channels = 0;
  const tirage_head_t *best = NULL;
  if (h)
    return h;
  /* Subset: the largest head containing every listed channel. */
  for (i = 0; i < tirage_head_count; i++)
    {
      const tirage_head_t *c = &tirage_heads[i];
      const char *p = list;
      int ok = 1;
      if (strcmp(c->driver, driver) != 0)
	continue;
      while (*p && ok)
	{
	  char tok[16];
	  size_t k = 0;
	  while (*p == ',' || isspace((unsigned char) *p))
	    p++;
	  while (*p && *p != ',' && !isspace((unsigned char) *p) && k < sizeof tok - 1)
	    tok[k++] = *p++;
	  tok[k] = '\0';
	  if (k && tirage_head_slot_index_qtr(c, tok) < 0)
	    ok = 0;
	}
      if (ok && c->channels > best_channels)
	{
	  best = c;
	  best_channels = c->channels;
	}
    }
  if (!best)
    ERR("no head of %s covers the quad channels [%s]", driver, list);
  return best;
}

tirage_curveset_t *
tirage_curveset_from_quad_string(const char *text, const char *driver, const char *name,
				 const char *source, char *err, size_t errlen)
{
  char *buf, *line, *next;
  char list[256] = "";
  char notes[4096] = "";
  const tirage_head_t *head;
  tirage_curveset_t *cs = NULL;
  tirage_input_t *in;
  double values[QUAD_POINTS];
  int nvals = 0, in_curve = 0, seen = 0;
  char abbr[16] = "";
  size_t slot_order_len = 0;
  char slot_order[512] = "";
  int i;

  if (!text || !driver)
    {
      ERR("no quad text or driver");
      return NULL;
    }
  buf = stp_strdup(text);
  line = buf;
  /* header */
  next = strchr(line, '\n');
  if (next)
    *next++ = '\0';
  rstrip(line);
  if (strncmp(line, "## QuadToneRIP", 14) != 0)
    {
      ERR("not a .quad curve file (first line: %.40s)", line);
      stp_free(buf);
      return NULL;
    }
  {
    const char *p = line + 14;
    while (*p && isspace((unsigned char) *p))
      p++;
    snprintf(list, sizeof list, "%s", p);
  }
  head = tirage_quad_pick_head(driver, list, err, errlen);
  if (!head)
    {
      stp_free(buf);
      return NULL;
    }
  cs = tirage_curveset_create(name, driver, head->channels);
  cs->inkset = stp_strdup(head->inkset);
  for (i = 0; i < head->channels; i++)
    {
      size_t l = strlen(head->slots[i].name);
      if (slot_order_len + l + 2 < sizeof slot_order)
	{
	  if (slot_order_len)
	    slot_order[slot_order_len++] = ' ';
	  memcpy(slot_order + slot_order_len, head->slots[i].name, l + 1);
	  slot_order_len += l;
	}
    }
  cs->slot_order = stp_strdup(slot_order);
  cs->source = source ? stp_strdup(source) : NULL;
  cs->source_format = stp_strdup("quad");
  cs->calibrated = 0;
  in = tirage_curveset_add_input(cs, "Gray");

#define FLUSH_CURVE() do {						\
    if (in_curve)							\
      {									\
	int idx;							\
	stp_curve_t *c;							\
	if (nvals != QUAD_POINTS)					\
	  {								\
	    ERR("channel %s has %d values, expected %d", abbr, nvals, QUAD_POINTS); \
	    goto fail;							\
	  }								\
	idx = tirage_head_slot_index_qtr(head, abbr);			\
	if (idx < 0)							\
	  {								\
	    ERR("channel %s is not a slot of %s (%s)", abbr, driver, head->qtr_header); \
	    goto fail;							\
	  }								\
	if (tirage_input_find_slot(in, head->slots[idx].name))		\
	  {								\
	    ERR("channel %s appears twice", abbr);			\
	    goto fail;							\
	  }								\
	c = tirage_curve_from_values(values, QUAD_POINTS);		\
	if (!c)								\
	  {								\
	    ERR("channel %s: invalid curve values", abbr);		\
	    goto fail;							\
	  }								\
	tirage_input_add_slot(in, head->slots[idx].name, c, 1.0);	\
	stp_curve_destroy(c);						\
	seen++;								\
      }									\
    in_curve = 0; nvals = 0;						\
  } while (0)

  for (line = next; line; line = next)
    {
      next = strchr(line, '\n');
      if (next)
	*next++ = '\0';
      rstrip(line);
      if (!*line)
	continue;
      if (line[0] == '#' || (!in_curve && isalpha((unsigned char) line[0])))
	{
	  char a[16];
	  int pos = 0, kind = curve_marker(line, a, sizeof a, &pos);
	  if (kind)
	    {
	      FLUSH_CURVE();
	      if (kind == 2 && !nth_code(list, pos, a, sizeof a))
		{
		  ERR("curve %d: the header (%s) has no such channel", pos, list);
		  goto fail;
		}
	      snprintf(abbr, sizeof abbr, "%s", a);
	      in_curve = 1;
	      continue;
	    }
	  if (!in_curve)
	    {
	      /* comment block before the first curve -> notes */
	      const char *p = line + 1;
	      if (*p == ' ')
		p++;
	      if (strlen(notes) + strlen(p) + 2 < sizeof notes)
		{
		  if (*notes)
		    strcat(notes, "\n");
		  strcat(notes, p);
		}
	    }
	  continue;
	}
      if (in_curve)
	{
	  char *end;
	  double v = strtod(line, &end);
	  if (end == line)
	    {
	      ERR("channel %s: bad value \"%s\"", abbr, line);
	      goto fail;
	    }
	  if (v < 0)
	    v = 0;
	  if (v > TIRAGE_CURVE_MAX)
	    v = TIRAGE_CURVE_MAX;
	  if (nvals < QUAD_POINTS)
	    values[nvals] = v;
	  nvals++;
	}
    }
  FLUSH_CURVE();
#undef FLUSH_CURVE
  if (!seen)
    {
      ERR("no curves found");
      goto fail;
    }
  if (*notes)
    cs->notes = stp_strdup(notes);
  stp_free(buf);
  return cs;
fail:
  stp_free(buf);
  tirage_curveset_free(cs);
  return NULL;
}

tirage_curveset_t *
tirage_curveset_from_quad_file(const char *path, const char *driver, const char *name,
			       char *err, size_t errlen)
{
  char *text = read_file(path);
  const char *base;
  tirage_curveset_t *cs;
  if (!text)
    {
      ERR("cannot read %s", path ? path : "(null)");
      return NULL;
    }
  base = strrchr(path, '/');
  base = base ? base + 1 : path;
  cs = tirage_curveset_from_quad_string(text, driver, name, base, err, errlen);
  stp_free(text);
  return cs;
}

tirage_curveset_t *
tirage_curveset_from_slot_dir(const char *dir, const char *driver, const char *name,
			      char *err, size_t errlen)
{
  const tirage_head_t *head = tirage_head_find(driver, 0);
  DIR *d;
  struct dirent *e;
  tirage_curveset_t *cs;
  tirage_input_t *in;
  int seen = 0;
  if (!head)
    {
      ERR("unknown driver %s", driver ? driver : "(null)");
      return NULL;
    }
  d = dir ? opendir(dir) : NULL;
  if (!d)
    {
      ERR("cannot open directory %s", dir ? dir : "(null)");
      return NULL;
    }
  cs = tirage_curveset_create(name, driver, head->channels);
  cs->inkset = stp_strdup(head->inkset);
  cs->source_format = stp_strdup("slot-xml-dir");
  cs->source = stp_strdup(dir);
  in = tirage_curveset_add_input(cs, "Gray");
  while ((e = readdir(d)) != NULL)
    {
      char slot[64], path[1024];
      size_t n = strlen(e->d_name);
      stp_curve_t *c;
      double lo, hi;
      if (n < 5 || strcmp(e->d_name + n - 4, ".xml") != 0 || n - 4 >= sizeof slot)
	continue;
      memcpy(slot, e->d_name, n - 4);
      slot[n - 4] = '\0';
      if (tirage_head_slot_index(head, slot) < 0)
	continue;
      snprintf(path, sizeof path, "%s/%s", dir, e->d_name);
      c = stp_curve_create_from_file(path);
      if (!c)
	{
	  ERR("%s: curve did not load", path);
	  closedir(d);
	  tirage_curveset_free(cs);
	  return NULL;
	}
      stp_curve_get_bounds(c, &lo, &hi);
      if (lo != 0.0 || hi != TIRAGE_CURVE_MAX)
	{
	  ERR("%s: bounds must be 0..65535", path);
	  stp_curve_destroy(c);
	  closedir(d);
	  tirage_curveset_free(cs);
	  return NULL;
	}
      tirage_input_add_slot(in, slot, c, 1.0);
      stp_curve_destroy(c);
      seen++;
    }
  closedir(d);
  if (!seen)
    {
      ERR("%s: no <SlotName>.xml files for %s (%s)", dir, driver, head->qtr_header);
      tirage_curveset_free(cs);
      return NULL;
    }
  return cs;
}
