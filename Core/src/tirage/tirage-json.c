/*
 * tirage-json.c — a small JSON reader for TirageChrome profiles.
 * Recursive descent over the whole text; the tree owns its strings.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifdef HAVE_CONFIG_H
#include <config.h>
#endif
#include <tirage/tirage-json.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <errno.h>

typedef struct
{
  const char *p;
  const char *start;
  int depth;
  char *err;
  size_t errlen;
} parser_t;

#define MAX_DEPTH 64

static void
fail(parser_t *ps, const char *msg)
{
  if (ps->err && ps->errlen && !ps->err[0])
    {
      long line = 1, col = 1;
      const char *q;
      for (q = ps->start; q < ps->p; q++)
	{
	  if (*q == '\n') { line++; col = 1; }
	  else col++;
	}
      snprintf(ps->err, ps->errlen, "JSON: %s at line %ld column %ld", msg, line, col);
    }
}

static tirage_json_t *
node_new(tirage_json_type_t type)
{
  tirage_json_t *n = calloc(1, sizeof *n);
  if (n)
    n->type = type;
  return n;
}

void
tirage_json_free(tirage_json_t *node)
{
  while (node)
    {
      tirage_json_t *next = node->next;
      tirage_json_free(node->first);
      free(node->key);
      free(node->string);
      free(node);
      node = next;
    }
}

static void
skip_ws(parser_t *ps)
{
  while (*ps->p == ' ' || *ps->p == '\t' || *ps->p == '\n' || *ps->p == '\r')
    ps->p++;
}

static int
hex4(const char *s, unsigned *out)
{
  unsigned v = 0;
  int i;
  for (i = 0; i < 4; i++)
    {
      char c = s[i];
      v <<= 4;
      if (c >= '0' && c <= '9') v |= (unsigned) (c - '0');
      else if (c >= 'a' && c <= 'f') v |= (unsigned) (c - 'a' + 10);
      else if (c >= 'A' && c <= 'F') v |= (unsigned) (c - 'A' + 10);
      else return 0;
    }
  *out = v;
  return 1;
}

static size_t
put_utf8(char *out, unsigned cp)
{
  if (cp < 0x80) { out[0] = (char) cp; return 1; }
  if (cp < 0x800) { out[0] = (char) (0xC0 | (cp >> 6)); out[1] = (char) (0x80 | (cp & 0x3F)); return 2; }
  if (cp < 0x10000) { out[0] = (char) (0xE0 | (cp >> 12)); out[1] = (char) (0x80 | ((cp >> 6) & 0x3F)); out[2] = (char) (0x80 | (cp & 0x3F)); return 3; }
  out[0] = (char) (0xF0 | (cp >> 18)); out[1] = (char) (0x80 | ((cp >> 12) & 0x3F));
  out[2] = (char) (0x80 | ((cp >> 6) & 0x3F)); out[3] = (char) (0x80 | (cp & 0x3F));
  return 4;
}

/* ps->p at the opening quote; returns a malloc'd string or NULL. */
static char *
parse_string(parser_t *ps)
{
  const char *s = ps->p + 1;
  size_t cap = 64, n = 0;
  char *out = malloc(cap);
  if (!out)
    {
      fail(ps, "out of memory");
      return NULL;
    }
  for (;;)
    {
      unsigned char c = (unsigned char) *s;
      if (c == '\0')
	{
	  fail(ps, "unterminated string");
	  free(out);
	  return NULL;
	}
      if (n + 8 > cap)
	{
	  char *bigger = realloc(out, cap *= 2);
	  if (!bigger)
	    {
	      free(out);
	      fail(ps, "out of memory");
	      return NULL;
	    }
	  out = bigger;
	}
      if (c == '"')
	{
	  s++;
	  break;
	}
      if (c < 0x20)
	{
	  ps->p = s;
	  fail(ps, "control character in string");
	  free(out);
	  return NULL;
	}
      if (c == '\\')
	{
	  unsigned cp;
	  s++;
	  switch (*s)
	    {
	    case '"': out[n++] = '"'; s++; break;
	    case '\\': out[n++] = '\\'; s++; break;
	    case '/': out[n++] = '/'; s++; break;
	    case 'b': out[n++] = '\b'; s++; break;
	    case 'f': out[n++] = '\f'; s++; break;
	    case 'n': out[n++] = '\n'; s++; break;
	    case 'r': out[n++] = '\r'; s++; break;
	    case 't': out[n++] = '\t'; s++; break;
	    case 'u':
	      if (!hex4(s + 1, &cp))
		{
		  ps->p = s;
		  fail(ps, "bad \\u escape");
		  free(out);
		  return NULL;
		}
	      s += 5;
	      if (cp >= 0xD800 && cp <= 0xDBFF && s[0] == '\\' && s[1] == 'u')
		{
		  unsigned lo;
		  if (hex4(s + 2, &lo) && lo >= 0xDC00 && lo <= 0xDFFF)
		    {
		      cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
		      s += 6;
		    }
		}
	      n += put_utf8(out + n, cp);
	      break;
	    default:
	      ps->p = s;
	      fail(ps, "bad escape");
	      free(out);
	      return NULL;
	    }
	  continue;
	}
      out[n++] = (char) c;
      s++;
    }
  out[n] = '\0';
  ps->p = s;
  return out;
}

static tirage_json_t *parse_value(parser_t *ps);

static tirage_json_t *
parse_container(parser_t *ps, int is_object)
{
  tirage_json_t *node = node_new(is_object ? TIRAGE_JSON_OBJECT : TIRAGE_JSON_ARRAY);
  tirage_json_t *last = NULL;
  char close = is_object ? '}' : ']';
  if (!node)
    {
      fail(ps, "out of memory");
      return NULL;
    }
  if (++ps->depth > MAX_DEPTH)
    {
      fail(ps, "nesting too deep");
      tirage_json_free(node);
      return NULL;
    }
  ps->p++;                      /* past '{' or '[' */
  skip_ws(ps);
  if (*ps->p == close)
    {
      ps->p++;
      ps->depth--;
      return node;
    }
  for (;;)
    {
      tirage_json_t *child;
      char *key = NULL;
      skip_ws(ps);
      if (is_object)
	{
	  if (*ps->p != '"')
	    {
	      fail(ps, "expected a member name");
	      tirage_json_free(node);
	      return NULL;
	    }
	  key = parse_string(ps);
	  if (!key)
	    {
	      tirage_json_free(node);
	      return NULL;
	    }
	  skip_ws(ps);
	  if (*ps->p != ':')
	    {
	      fail(ps, "expected ':'");
	      free(key);
	      tirage_json_free(node);
	      return NULL;
	    }
	  ps->p++;
	}
      child = parse_value(ps);
      if (!child)
	{
	  free(key);
	  tirage_json_free(node);
	  return NULL;
	}
      child->key = key;
      if (last)
	last->next = child;
      else
	node->first = child;
      last = child;
      node->count++;
      skip_ws(ps);
      if (*ps->p == ',')
	{
	  ps->p++;
	  continue;
	}
      if (*ps->p == close)
	{
	  ps->p++;
	  ps->depth--;
	  return node;
	}
      fail(ps, is_object ? "expected ',' or '}'" : "expected ',' or ']'");
      tirage_json_free(node);
      return NULL;
    }
}

static tirage_json_t *
parse_value(parser_t *ps)
{
  tirage_json_t *node;
  skip_ws(ps);
  switch (*ps->p)
    {
    case '{':
      return parse_container(ps, 1);
    case '[':
      return parse_container(ps, 0);
    case '"':
      node = node_new(TIRAGE_JSON_STRING);
      if (!node)
	{
	  fail(ps, "out of memory");
	  return NULL;
	}
      node->string = parse_string(ps);
      if (!node->string)
	{
	  tirage_json_free(node);
	  return NULL;
	}
      return node;
    case 't':
      if (strncmp(ps->p, "true", 4) == 0)
	{
	  node = node_new(TIRAGE_JSON_BOOL);
	  if (node) node->number = 1;
	  ps->p += 4;
	  return node;
	}
      break;
    case 'f':
      if (strncmp(ps->p, "false", 5) == 0)
	{
	  node = node_new(TIRAGE_JSON_BOOL);
	  ps->p += 5;
	  return node;
	}
      break;
    case 'n':
      if (strncmp(ps->p, "null", 4) == 0)
	{
	  node = node_new(TIRAGE_JSON_NULL);
	  ps->p += 4;
	  return node;
	}
      break;
    default:
      if (*ps->p == '-' || (*ps->p >= '0' && *ps->p <= '9'))
	{
	  char *end;
	  double d;
	  errno = 0;
	  d = strtod(ps->p, &end);
	  if (end == ps->p)
	    break;
	  node = node_new(TIRAGE_JSON_NUMBER);
	  if (node) node->number = d;
	  ps->p = end;
	  return node;
	}
      break;
    }
  fail(ps, *ps->p ? "unexpected character" : "unexpected end of text");
  return NULL;
}

tirage_json_t *
tirage_json_parse(const char *text, char *err, size_t errlen)
{
  parser_t ps;
  tirage_json_t *root;
  if (err && errlen)
    err[0] = '\0';
  if (!text)
    {
      if (err && errlen)
	snprintf(err, errlen, "JSON: no text");
      return NULL;
    }
  ps.p = ps.start = text;
  ps.depth = 0;
  ps.err = err;
  ps.errlen = errlen;
  /* Skip a UTF-8 byte-order mark. */
  if ((unsigned char) ps.p[0] == 0xEF && (unsigned char) ps.p[1] == 0xBB && (unsigned char) ps.p[2] == 0xBF)
    ps.p += 3;
  root = parse_value(&ps);
  if (!root)
    return NULL;
  skip_ws(&ps);
  if (*ps.p)
    {
      fail(&ps, "text after the document");
      tirage_json_free(root);
      return NULL;
    }
  return root;
}

tirage_json_t *
tirage_json_parse_file(const char *path, char *err, size_t errlen)
{
  FILE *fp = fopen(path, "rb");
  char *buf;
  long len;
  tirage_json_t *root;
  if (!fp)
    {
      if (err && errlen)
	snprintf(err, errlen, "cannot open %s: %s", path, strerror(errno));
      return NULL;
    }
  fseek(fp, 0, SEEK_END);
  len = ftell(fp);
  fseek(fp, 0, SEEK_SET);
  if (len < 0 || len > 64L * 1024 * 1024)
    {
      fclose(fp);
      if (err && errlen)
	snprintf(err, errlen, "%s: unreasonable size", path);
      return NULL;
    }
  buf = malloc((size_t) len + 1);
  if (!buf || fread(buf, 1, (size_t) len, fp) != (size_t) len)
    {
      fclose(fp);
      free(buf);
      if (err && errlen)
	snprintf(err, errlen, "cannot read %s", path);
      return NULL;
    }
  fclose(fp);
  buf[len] = '\0';
  root = tirage_json_parse(buf, err, errlen);
  free(buf);
  return root;
}

const tirage_json_t *
tirage_json_get(const tirage_json_t *obj, const char *key)
{
  const tirage_json_t *c;
  if (!obj || obj->type != TIRAGE_JSON_OBJECT || !key)
    return NULL;
  for (c = obj->first; c; c = c->next)
    if (c->key && strcmp(c->key, key) == 0)
      return c;
  return NULL;
}

const char *
tirage_json_get_string(const tirage_json_t *obj, const char *key)
{
  const tirage_json_t *c = tirage_json_get(obj, key);
  return (c && c->type == TIRAGE_JSON_STRING) ? c->string : NULL;
}

int
tirage_json_get_number(const tirage_json_t *obj, const char *key, double *out)
{
  const tirage_json_t *c = tirage_json_get(obj, key);
  if (!c || c->type != TIRAGE_JSON_NUMBER)
    return 0;
  if (out)
    *out = c->number;
  return 1;
}

const tirage_json_t *
tirage_json_at(const tirage_json_t *array, size_t index)
{
  const tirage_json_t *c;
  if (!array || (array->type != TIRAGE_JSON_ARRAY && array->type != TIRAGE_JSON_OBJECT))
    return NULL;
  for (c = array->first; c && index > 0; c = c->next)
    index--;
  return c;
}
