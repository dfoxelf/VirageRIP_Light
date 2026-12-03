/*
 * tirage-heads.h — TirageRIP head-slot registry.
 *
 * One entry per (driver, Extended inkset): the raw channel count and, in
 * raw-index order, the physical head slots with their ESC/P2 color and
 * subchannel codes and their QuadToneRIP channel abbreviations. The table
 * (tirage-heads.c) is generated at build time from the curated Gutenprint
 * XML by tools/New-HeadTable.ps1; the lookups live in tirage-heads-util.c.
 *
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifndef TIRAGE_HEADS_H
#define TIRAGE_HEADS_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct
{
  const char *name;        /* Gutenprint subchannel name, e.g. "LightBlack" */
  const char *text;        /* human-readable, e.g. "Light Black" */
  const char *qtr;         /* QuadToneRIP abbreviation, e.g. "LK" */
  int color;               /* ESC/P2 color code (ESC i / ESC ( r) */
  int subchannel;          /* ESC/P2 subchannel code */
  int aux;                 /* 1 for auxiliary channels (gloss) */
} tirage_slot_t;

typedef struct
{
  const char *driver;      /* Gutenprint driver id, e.g. "escp2-p800" */
  int model;               /* Gutenprint escp2 model number */
  const char *printer;     /* long printer name */
  const char *inkgroup;    /* ink XML file (provenance), data-relative */
  const char *inkset;      /* Extended inkset name, e.g. "PhysicalCMYKkk" */
  int channels;            /* raw channel count (== RawChannels value) */
  const char *qtr_header;  /* "K,LK,LLK,C,LC,M,LM,Y" in raw-index order */
  const tirage_slot_t *slots;   /* channels entries, raw-index order */
  int supported;           /* 0 for placeholders (no driver support yet) */
} tirage_head_t;

extern const tirage_head_t tirage_heads[];
extern const int tirage_head_count;

/* The head for a driver with exactly `channels` raw channels; with
   channels <= 0, the head with the most channels. NULL if none. */
extern const tirage_head_t *tirage_head_find(const char *driver, int channels);

/* The head for a driver whose slot set matches a QuadToneRIP header list
   ("K,C,M,Y,LC,LM,LK,LLK" — any order, exact set). NULL if none. */
extern const tirage_head_t *tirage_head_find_by_qtr(const char *driver,
                                                    const char *qtr_list);

/* Raw index of a slot by Gutenprint name, or -1. */
extern int tirage_head_slot_index(const tirage_head_t *head, const char *name);

/* Raw index of a slot by QTR abbreviation, or -1. */
extern int tirage_head_slot_index_qtr(const tirage_head_t *head, const char *qtr);

/* QuadToneRIP channel order of a head as raw slot indexes: K (MK when the
   head has no K), C, M, Y, LC, LM, LK, LLK, then V, MK, R, B, OR, GR, PK, GL,
   then anything else in raw order. QTR ink-separation charts number their
   inks in this order. Fills order[0..channels-1]; returns the count. */
extern int tirage_head_qtr_order(const tirage_head_t *head, int *order, int max);

/* The same order as text ("K C M Y LC LM LK LLK" with sep between tokens). */
extern const char *tirage_head_qtr_order_string(const tirage_head_t *head, char *buf,
                                                size_t len, const char *sep);

#ifdef __cplusplus
}
#endif

#endif /* TIRAGE_HEADS_H */
