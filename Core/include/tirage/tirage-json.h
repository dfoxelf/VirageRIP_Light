/*
 * tirage-json.h — a small JSON reader (RFC 8259) for TirageChrome profiles.
 * Parses a document into a tree; strings are UTF-8, numbers are doubles.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifndef TIRAGE_JSON_H
#define TIRAGE_JSON_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum
{
  TIRAGE_JSON_NULL,
  TIRAGE_JSON_BOOL,
  TIRAGE_JSON_NUMBER,
  TIRAGE_JSON_STRING,
  TIRAGE_JSON_ARRAY,
  TIRAGE_JSON_OBJECT
} tirage_json_type_t;

typedef struct tirage_json tirage_json_t;

struct tirage_json
{
  tirage_json_type_t type;
  char *key;                 /* object members: the member name, else NULL */
  char *string;              /* STRING */
  double number;             /* NUMBER, BOOL (0/1) */
  tirage_json_t *first;      /* ARRAY/OBJECT: first child */
  tirage_json_t *next;       /* next sibling */
  size_t count;              /* ARRAY/OBJECT: number of children */
};

/* Parse a whole document. NULL and a message in err on any syntax error. */
extern tirage_json_t *tirage_json_parse(const char *text, char *err, size_t errlen);
extern tirage_json_t *tirage_json_parse_file(const char *path, char *err, size_t errlen);
extern void tirage_json_free(tirage_json_t *node);

/* Lookups (NULL when absent or of another type). */
extern const tirage_json_t *tirage_json_get(const tirage_json_t *obj, const char *key);
extern const char *tirage_json_get_string(const tirage_json_t *obj, const char *key);
extern int tirage_json_get_number(const tirage_json_t *obj, const char *key, double *out);
extern const tirage_json_t *tirage_json_at(const tirage_json_t *array, size_t index);

#ifdef __cplusplus
}
#endif

#endif /* TIRAGE_JSON_H */
