/*
 * tirage-heads-util.c — lookups over the generated head registry.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <tirage/tirage-heads.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <ctype.h>

const tirage_head_t *
tirage_head_find(const char *driver, int channels)
{
  const tirage_head_t *best = NULL;
  int i;
  if (!driver)
    return NULL;
  for (i = 0; i < tirage_head_count; i++)
    {
      const tirage_head_t *h = &tirage_heads[i];
      if (strcmp(h->driver, driver) != 0)
	continue;
      if (channels > 0)
	{
	  if (h->channels == channels)
	    return h;
	}
      else if (!best || h->channels > best->channels)
	best = h;
    }
  return best;
}

/* Split "A,B,C" into up-to-`max` trimmed tokens; returns count. */
static int
split_list(const char *list, char tokens[][16], int max)
{
  int n = 0;
  const char *p = list;
  while (p && *p && n < max)
    {
      int len = 0;
      while (*p && (isspace((unsigned char) *p) || *p == ','))
	p++;
      while (*p && *p != ',' && !isspace((unsigned char) *p) && len < 15)
	tokens[n][len++] = *p++;
      tokens[n][len] = '\0';
      if (len)
	n++;
      while (*p && *p != ',')
	p++;
    }
  return n;
}

const tirage_head_t *
tirage_head_find_by_qtr(const char *driver, const char *qtr_list)
{
  char want[64][16];
  int nwant, i;
  if (!driver || !qtr_list)
    return NULL;
  nwant = split_list(qtr_list, want, 64);
  for (i = 0; i < tirage_head_count; i++)
    {
      const tirage_head_t *h = &tirage_heads[i];
      int j, ok = 1;
      if (strcmp(h->driver, driver) != 0 || h->channels != nwant)
	continue;
      for (j = 0; j < nwant && ok; j++)
	if (tirage_head_slot_index_qtr(h, want[j]) < 0)
	  ok = 0;
      if (ok)
	return h;
    }
  return NULL;
}

int
tirage_head_slot_index(const tirage_head_t *head, const char *name)
{
  int i;
  if (!head || !name)
    return -1;
  for (i = 0; i < head->channels; i++)
    if (strcmp(head->slots[i].name, name) == 0)
      return i;
  return -1;
}

int
tirage_head_slot_index_qtr(const tirage_head_t *head, const char *qtr)
{
  int i;
  if (!head || !qtr)
    return -1;
  for (i = 0; i < head->channels; i++)
    if (strcmp(head->slots[i].qtr, qtr) == 0)
      return i;
  return -1;
}

/* QuadToneRIP numbers a printer's channels K,C,M,Y,LC,LM,LK,LLK,... (the
   .quad header order); its ink-separation charts select inks by that number.
   The registry keeps slots in raw (Gutenprint) order, so derive the QTR order
   here: a fixed precedence list, MK standing in for K on heads without a K
   channel (R1800/R1900 print "MK,C,M,Y,R,B,PK,GL"), extras in raw order. */
int
tirage_head_qtr_order(const tirage_head_t *head, int *order, int max)
{
  static const char *const first[] = { "K", "C", "M", "Y", "LC", "LM", "LK", "LLK" };
  static const char *const rest[] = { "V", "MK", "R", "B", "OR", "GR", "PK", "GL" };
  int used[64];
  int n = 0, i, j;
  if (!head || !order || max <= 0)
    return 0;
  memset(used, 0, sizeof used);
  for (i = 0; i < (int) (sizeof first / sizeof first[0]) && n < max; i++)
    {
      int idx = tirage_head_slot_index_qtr(head, first[i]);
      if (idx < 0 && i == 0)
	idx = tirage_head_slot_index_qtr(head, "MK");
      if (idx >= 0 && idx < 64 && !used[idx])
	{
	  used[idx] = 1;
	  order[n++] = idx;
	}
    }
  for (i = 0; i < (int) (sizeof rest / sizeof rest[0]) && n < max; i++)
    {
      int idx = tirage_head_slot_index_qtr(head, rest[i]);
      if (idx >= 0 && idx < 64 && !used[idx])
	{
	  used[idx] = 1;
	  order[n++] = idx;
	}
    }
  for (j = 0; j < head->channels && j < 64 && n < max; j++)
    if (!used[j])
      {
	used[j] = 1;
	order[n++] = j;
      }
  return n;
}

const char *
tirage_head_qtr_order_string(const tirage_head_t *head, char *buf, size_t len, const char *sep)
{
  int order[64];
  int n = tirage_head_qtr_order(head, order, 64), i;
  size_t used = 0;
  if (!buf || len == 0)
    return "";
  buf[0] = '\0';
  for (i = 0; i < n; i++)
    {
      int w = snprintf(buf + used, len - used, "%s%s", i ? (sep ? sep : " ") : "",
		       head->slots[order[i]].qtr);
      if (w < 0 || (size_t) w >= len - used)
	break;
      used += (size_t) w;
    }
  return buf;
}
