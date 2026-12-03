/*
 * tirage-curveset.h — the .tiragecurves calibration package.
 * See docs/curveset-format.md. Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifndef TIRAGE_CURVESET_H
#define TIRAGE_CURVESET_H

#include <stdio.h>
#include <gutenprint/gutenprint.h>
#include <tirage/tirage-heads.h>

#ifdef __cplusplus
extern "C" {
#endif

#define TIRAGE_MAX_SLOTS  16
#define TIRAGE_MAX_INPUTS 8
#define TIRAGE_CURVE_MAX  65535.0

typedef struct
{
  char *name;              /* head slot (Gutenprint subchannel name) */
  double darkness;         /* 0..1, default 1.0 */
  stp_curve_t *curve;      /* owned; bounds 0..65535 */
} tirage_slot_curve_t;

typedef struct
{
  char *name;              /* "Gray", "Black", "Cyan", ... */
  int n_slots;
  tirage_slot_curve_t slots[TIRAGE_MAX_SLOTS];
} tirage_input_t;

typedef struct
{
  char *slot;              /* head slot (Gutenprint subchannel name) */
  char *ink;               /* role: "black", "cyan", "magenta", "yellow", ... */
  double darkness;         /* 0..1 relative darkness of the full ink (dither ordering) */
} tirage_channel_t;

typedef struct
{
  int version;
  char *name;
  /* printer */
  char *driver;
  char *inkset;
  int raw_channels;
  char *slot_order;
  /* calibration */
  char *resolution;
  int bits;                /* 0 = unknown */
  int ink_type;            /* -1 = unknown */
  char *drop_sizes;
  char *black_position;
  char *media_type;
  char *input_slot;
  char *dither;
  char *direction;
  int calibrated;
  /* meta */
  char *ink_set_label;
  char *source;
  char *source_format;
  char *generator;
  char *created;
  char *notes;
  /* channel roles: what ink sits in each slot ("channels" block of a .tcp;
     any ink can be in any cartridge, so a CMYK profile must say which slots
     are the black dilutions and which carry the colours) */
  int n_channels;
  int darkness_known;      /* 1 when the profile states per-slot darkness */
  tirage_channel_t channels[TIRAGE_MAX_SLOTS];
  /* curves */
  char *mode;              /* "grayscale" | "cmyk" (derived from the inputs) */
  int n_inputs;
  tirage_input_t inputs[TIRAGE_MAX_INPUTS];
} tirage_curveset_t;

/* Ink roles a channel can carry. */
extern const char *const tirage_ink_roles[];   /* "black", "cyan", ... NULL */
/* The channel entry for a slot (Gutenprint name), or NULL. */
extern const tirage_channel_t *tirage_curveset_find_channel(const tirage_curveset_t *cs,
							    const char *slot);

/* Load a profile of any accepted format, chosen by extension:
     .tcp           TirageChrome Profile (JSON; version 1 files need `driver`)
     .quad          QuadToneRIP curve (grayscale; needs `driver` to map inks)
     anything else  .tiragecurves XML
   `driver` is the queue's driver id (may be NULL for self-describing files).
   On failure return NULL and write a message into err. */
extern tirage_curveset_t *tirage_curveset_load_for(const char *path, const char *driver,
						   char *err, size_t errlen);
/* tirage_curveset_load_for plus the checks the filter makes before it prints
   through the profile on a queue with `driver` (tirage_job_set_curveset):
   the profile was made for that driver, the printer has a head with its
   channel count, and every slot it uses is on that head. The resolution
   check is left out, as it depends on the job. NULL with the reason in err
   when the filter would refuse the file. */
extern tirage_curveset_t *tirage_curveset_load_checked(const char *path, const char *driver,
						       char *err, size_t errlen);
extern tirage_curveset_t *tirage_curveset_load(const char *path, char *err, size_t errlen);
extern tirage_curveset_t *tirage_curveset_load_string(const char *xml, char *err, size_t errlen);

/* Profile files in a queue folder: extensions in lookup order, NULL-ended. */
extern const char *const tirage_profile_extensions[];
/* If `filename` ends in a profile extension, copy the base name to `out`
   and return 1 (the extension index + 1); else 0. */
extern int tirage_profile_basename(const char *filename, char *out, size_t outlen);
/* "<dir>/<name>.<ext>" for the first extension that exists, else a file whose
   sanitized base name is `name`. 0 = found and readable (path set); -2 = found
   but this process cannot read it (path set to that file — its permissions
   leave out the print system's user, typically a file dropped in by hand
   with owner-only permissions); -1 = no such profile. */
extern int tirage_profile_locate(const char *dir, const char *name, char *path, size_t pathlen);
/* Gives every profile file in `dir` read permission for all users, so the
   CUPS filter (its own user) can open one dropped in by hand with owner-only
   permissions. Regular files with a profile extension only: links and other
   files are left alone. Each change, and each failure, is reported to
   `report` when it is not NULL. Returns the number of files changed, or -1
   when `dir` cannot be read. */
extern int tirage_profiles_make_readable(const char *dir, FILE *report);
/* A valid profile name from a file base name (unsafe chars -> '_'). */
extern void tirage_curveset_sanitize_name(const char *base, char *out, size_t outlen);
/* "grayscale" or "cmyk" from the inputs a set carries (also sets cs->mode). */
extern const char *tirage_curveset_mode(tirage_curveset_t *cs);

/* Check the set against a head: channel count, inkset (if given), slot
   names, uniqueness. Returns 0 if OK, -1 with a message otherwise. */
extern int tirage_curveset_validate(const tirage_curveset_t *cs,
				    const tirage_head_t *head,
				    char *err, size_t errlen);

/* Build/write (used by importers and the app-side tests). */
extern tirage_curveset_t *tirage_curveset_create(const char *name, const char *driver,
						 int raw_channels);
extern tirage_input_t *tirage_curveset_add_input(tirage_curveset_t *cs, const char *name);
extern int tirage_input_add_slot(tirage_input_t *in, const char *slot,
				 const stp_curve_t *curve, double darkness);
extern int tirage_curveset_write(const tirage_curveset_t *cs, FILE *fp);
extern int tirage_curveset_write_file(const tirage_curveset_t *cs, const char *path);
extern void tirage_curveset_free(tirage_curveset_t *cs);

extern const tirage_input_t *tirage_curveset_find_input(const tirage_curveset_t *cs,
							const char *name);
extern const tirage_slot_curve_t *tirage_input_find_slot(const tirage_input_t *in,
							 const char *slot);
extern int tirage_curveset_name_valid(const char *name);

/* Convenience: a 0..65535 linear curve from `count` integer values. */
extern stp_curve_t *tirage_curve_from_values(const double *values, size_t count);

#ifdef __cplusplus
}
#endif

#endif /* TIRAGE_CURVESET_H */

/* ---- importers (tirage-quad.c) ---------------------------------------- */
#ifdef __cplusplus
extern "C" {
#endif
/* QuadToneRIP .quad: "## QuadToneRIP K,C,M,Y,..." header, "# X Curve" blocks
   of 256 values. Slots are mapped through the head's QTR abbreviations; the
   head is chosen for `driver` (exact abbreviation set first, else the largest
   head containing every listed channel). Curves are 0..65535 linear;
   sourceFormat="qtr-quad", calibrated=false. */
extern tirage_curveset_t *tirage_curveset_from_quad_file(const char *path, const char *driver,
							 const char *name, char *err, size_t errlen);
extern tirage_curveset_t *tirage_curveset_from_quad_string(const char *text, const char *driver,
							   const char *name, const char *source,
							   char *err, size_t errlen);
/* TirageChrome Profile (.tcp, JSON): version 2 (mode + inputs keyed by
   ink) or version 1 (kind/quadCurves/inkList). `driver` is required for
   version 1 files and checked against printer.driver for version 2. */
extern tirage_curveset_t *tirage_curveset_from_tcp_file(const char *path, const char *driver,
							char *err, size_t errlen);
extern tirage_curveset_t *tirage_curveset_from_tcp_string(const char *json, const char *driver,
							  const char *name_hint,
							  char *err, size_t errlen);
/* The head for `driver` whose QTR abbreviation set equals `list`
   ("K,C,LK,..."), else the largest head containing every listed channel. */
extern const tirage_head_t *tirage_quad_pick_head(const char *driver, const char *list,
						  char *err, size_t errlen);

/* Directory of per-slot Gutenprint curve files (<SlotName>.xml, the legacy
   QuadToneProfiler export). Every file whose basename is a slot of the head
   becomes that slot's Gray curve. */
extern tirage_curveset_t *tirage_curveset_from_slot_dir(const char *dir, const char *driver,
							const char *name, char *err, size_t errlen);
#ifdef __cplusplus
}
#endif
