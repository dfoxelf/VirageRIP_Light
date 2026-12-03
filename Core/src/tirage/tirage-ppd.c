/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * Windows port contributions; original authorship and license notices follow.
 */

/* Windows adaptation, 2026-11-14. See docs/windows/PORT_CHANGES.txt. */
/*
 * tirage-ppd.c — write a TirageRIP PPD for one Epson driver.
 *
 * The PPD exposes only what a pre-linearized workflow needs: page size,
 * paper feed, resolution (NNNxMMMdpi keywords mapped to driver names in
 * *TirageResolutionMap), media type (hardware parameters only), the
 * TirageRIP print modes, profile selection, calibration ink, dither, head
 * direction, extra passes, and an
 * Advanced Features group (dry time per pass, platen gap, paper thickness,
 * pass interleave), in four groups (Paper, Print Quality, TirageRIP,
 * Advanced Features). Every other Gutenprint parameter stays at its driver
 * default.
 *
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifdef HAVE_CONFIG_H
#include <config.h>
#endif
#include <tirage/tirage.h>
#include <tirage/tirage-ppd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <dirent.h>
#include <sys/stat.h>


typedef struct
{
  const char *name, *text;
  double width, height, left, right, bottom, top;
} papersize_row_t;

typedef struct { const char *name, *text; } named_choice_t;

/* The Paper Size menu: the standard inkjet sheets, each listed only where
   the driver takes it (no wider or longer than the printer's paper path).
   Names are the driver's keywords, the standard PPD names where one exists,
   so applications and presets recognize them. macOS shows its own name for
   the standard sizes; for the others the text is the paper's identity in
   saved settings, so those texts stay as the driver had them (only
   "Engineering C 17x22" is reworded, no preset used it). Everything else is a
   custom size. No landscape twins ("_trans"): macOS takes a listed paper
   of the same dimensions for a custom one, so a 24 x 18 in custom sheet
   came back from a print as "ArchC transposed". */
static const named_choice_t paper_sizes[] = {
  { "c8x10", "8x10" },
  { "A4", "A4" },
  { "Letter", "Letter" },
  { "Legal", "Legal" },
  { "Tabloid", "Tabloid" },
  { "A3", "A3" },
  { "SuperB", "Super B 13x19" },
  { "A2", "A2" },
  { "EngineeringC", "17 x 22 in" },
  { "A1", "A1" },
};

/* PPD translation strings: strip characters PPD dislikes and stop at 80
   characters (libcups refuses to open a PPD with a longer choice text). */
#define PPD_TEXT_MAX 80
static void
put_escaped_text(FILE *fp, const char *s)
{
  int n = 0;
  for (; s && *s && n < PPD_TEXT_MAX; s++, n++)
    if (*s == ':' || *s == '"' || *s == '\n')
      fputc(' ', fp);
    else
      fputc(*s, fp);
}

/* One line of the skipped list (TIRAGE_PROFILES_SKIPPED): file name, its
   modification time, reason. A tab or line break would break the line: a
   file name with one is left out (the pane then offers the file, as it did
   before there was a list). A reason can quote the file's own bytes (a
   .quad's first line, cut at 40 bytes): control characters become spaces
   and anything that is not well-formed UTF-8 becomes '?', so the list
   stays readable as text. */
static void
put_skipped(FILE *fp, const char *file, const struct stat *st, const char *reason)
{
  const unsigned char *s = (const unsigned char *) reason;
  if (strpbrk(file, "\t\r\n"))
    return;
#ifdef _WIN32
  fprintf(fp, "%s\t%lld.%09ld\t", file, (long long) st->st_mtime, 0L);
#else
  fprintf(fp, "%s\t%lld.%09ld\t", file, (long long) st->st_mtimespec.tv_sec, (long) st->st_mtimespec.tv_nsec);
#endif
  while (*s)
    {
      int n = *s < 0x80 ? 1 : *s >= 0xc2 && *s <= 0xdf ? 2 : *s >= 0xe0 && *s <= 0xef ? 3 : *s >= 0xf0 && *s <= 0xf4 ? 4 : 0;
      int i;
      for (i = 1; i < n; i++)
	if ((s[i] & 0xc0) != 0x80)
	  n = 0;
      if (n == 0)
	fputc('?', fp);
      else if (n == 1)
	fputc(*s < 0x20 || *s == 0x7f ? ' ' : *s, fp);
      else
	fwrite(s, 1, (size_t) n, fp);
      s += n ? n : 1;
    }
  fputc('\n', fp);
}

static void
print_page_sizes(FILE *fp, stp_vars_t *v)
{
  stp_parameter_t desc;
  int i, cur = 0, variable;
  const int num_sizes = (int) (sizeof paper_sizes / sizeof paper_sizes[0]);
  const char *deflt = NULL;
  papersize_row_t rows[sizeof paper_sizes / sizeof paper_sizes[0]];
  stp_dimension_t maxw, maxh, minw, minh;
  stp_describe_parameter(v, "PageSize", &desc);
  stp_get_size_limit(v, &maxw, &maxh, &minw, &minh);
  variable = stp_string_list_is_present(desc.bounds.str, "Custom") != 0;
  for (i = 0; i < num_sizes; i++)
    {
      const stp_papersize_t *ps;
      stp_dimension_t w, h, l, r, b, t;
      if (!stp_string_list_is_present(desc.bounds.str, paper_sizes[i].name))
	continue;
      ps = stp_describe_papersize(v, paper_sizes[i].name);
      if (!ps || ps->width <= 0 || ps->height <= 0 || ps->width > maxw || ps->height > maxh)
	continue;
      stp_set_string_parameter(v, "PageSize", paper_sizes[i].name);
      stp_get_media_size(v, &w, &h);
      stp_get_maximum_imageable_area(v, &l, &r, &b, &t);
      if (l < 0) l = 0;
      if (r > w) r = w;
      if (b > h) b = h;
      if (t < 0) t = 0;
      rows[cur].name = paper_sizes[i].name;
      rows[cur].text = paper_sizes[i].text;
      rows[cur].width = w;
      rows[cur].height = h;
      rows[cur].left = l;
      rows[cur].right = r;
      rows[cur].bottom = h - b;
      rows[cur].top = h - t;
      if (desc.deflt.str && strcmp(desc.deflt.str, rows[cur].name) == 0)
	deflt = rows[cur].name;
      cur++;
      stp_clear_string_parameter(v, "PageSize");
    }
  /* The driver's default is the first paper of its list, Letter, which
     every printer here takes; should it ever not be listed, Letter is. */
  if (!deflt)
    deflt = "Letter";
  fprintf(fp, "*VariablePaperSize: %s\n\n", variable ? "true" : "false");
  fputs("*OpenUI *PageSize/Media Size: PickOne\n*OPOptionHints PageSize: \"dropdown\"\n"
	"*OrderDependency: 10 AnySetup *PageSize\n", fp);
  fprintf(fp, "*DefaultPageSize: %s\n", deflt);
  for (i = 0; i < cur; i++)
    {
      fprintf(fp, "*PageSize %s/", rows[i].name);
      put_escaped_text(fp, rows[i].text);
      fprintf(fp, ":\t\"<</PageSize[%.3f %.3f]/ImagingBBox null>>setpagedevice\"\n",
	      rows[i].width, rows[i].height);
    }
  fputs("*CloseUI: *PageSize\n\n*OpenUI *PageRegion/Media Size: PickOne\n"
	"*OPOptionHints PageRegion: \"dropdown\"\n*OrderDependency: 10 AnySetup *PageRegion\n", fp);
  fprintf(fp, "*DefaultPageRegion: %s\n", deflt);
  for (i = 0; i < cur; i++)
    {
      fprintf(fp, "*PageRegion %s/", rows[i].name);
      put_escaped_text(fp, rows[i].text);
      fprintf(fp, ":\t\"<</PageSize[%.3f %.3f]/ImagingBBox null>>setpagedevice\"\n",
	      rows[i].width, rows[i].height);
    }
  fputs("*CloseUI: *PageRegion\n\n", fp);
  fprintf(fp, "*DefaultImageableArea: %s\n", deflt);
  for (i = 0; i < cur; i++)
    {
      fprintf(fp, "*ImageableArea %s/", rows[i].name);
      put_escaped_text(fp, rows[i].text);
      fprintf(fp, ":\t\"%.3f %.3f %.3f %.3f\"\n", rows[i].left, rows[i].bottom, rows[i].right, rows[i].top);
    }
  fprintf(fp, "\n*DefaultPaperDimension: %s\n", deflt);
  for (i = 0; i < cur; i++)
    {
      fprintf(fp, "*PaperDimension %s/", rows[i].name);
      put_escaped_text(fp, rows[i].text);
      fprintf(fp, ":\t\"%.3f %.3f\"\n", rows[i].width, rows[i].height);
    }
  fputs("\n", fp);
  if (variable)
    {
      stp_dimension_t w, h, l, r, b, t;
      stp_set_string_parameter(v, "PageSize", "Custom");
      stp_get_media_size(v, &w, &h);
      stp_get_maximum_imageable_area(v, &l, &r, &b, &t);
      if (l < 0) l = 0;
      if (t < 0) t = 0;
      if (b > h) b = h;
      if (r > w) w = r;
      fprintf(fp, "*MaxMediaWidth:  \"%.3f\"\n*MaxMediaHeight: \"%.3f\"\n", maxw, maxh);
      fprintf(fp, "*HWMargins:      %.3f %.3f %.3f %.3f\n", l, h - b, w - r, t);
      fputs("*CustomPageSize True: \"pop pop pop <</PageSize[5 -2 roll]/ImagingBBox null>>setpagedevice\"\n", fp);
      fprintf(fp, "*ParamCustomPageSize Width:        1 points %.3f %.3f\n", minw, maxw);
      fprintf(fp, "*ParamCustomPageSize Height:       2 points %.3f %.3f\n", minh, maxh);
      fputs("*ParamCustomPageSize WidthOffset:  3 points 0 0\n"
	    "*ParamCustomPageSize HeightOffset: 4 points 0 0\n"
	    "*ParamCustomPageSize Orientation:  5 int 0 0\n\n", fp);
      stp_clear_string_parameter(v, "PageSize");
    }
  stp_parameter_description_destroy(&desc);
}

/* A driver string-list parameter as a PickOne, choice names = driver names. */
static void
print_list_option(FILE *fp, stp_vars_t *v, const char *param, const char *keyword,
		  const char *title, const char *code_fmt, int order)
{
  stp_parameter_t desc;
  int i;
  stp_describe_parameter(v, param, &desc);
  if (desc.p_type == STP_PARAMETER_TYPE_STRING_LIST && desc.is_active && desc.bounds.str &&
      stp_string_list_count(desc.bounds.str) > 0)
    {
      fprintf(fp, "*OpenUI *%s/%s: PickOne\n*OPOptionHints %s: \"dropdown\"\n"
	      "*OrderDependency: %d AnySetup *%s\n", keyword, title, keyword, order, keyword);
      fprintf(fp, "*Default%s: %s\n", keyword, desc.deflt.str ? desc.deflt.str : stp_string_list_param(desc.bounds.str, 0)->name);
      for (i = 0; i < (int) stp_string_list_count(desc.bounds.str); i++)
	{
	  const stp_param_string_t *opt = stp_string_list_param(desc.bounds.str, i);
	  fprintf(fp, "*%s %s/", keyword, opt->name);
	  put_escaped_text(fp, opt->text);
	  fputs(":\t\"", fp);
	  if (code_fmt)
	    fprintf(fp, code_fmt, opt->name);
	  fputs("\"\n", fp);
	}
      fprintf(fp, "*CloseUI: *%s\n\n", keyword);
    }
  stp_parameter_description_destroy(&desc);
}

/* Paper Feed: the driver's input slots, each followed by a ", borderless"
   variant when the printer supports full bleed (choice name <slot>Borderless;
   the filter sets FullBleed and the base slot). Slots whose own text already
   says borderless (Pro roll cut modes) are left as they are. */
static void
print_feed_option(FILE *fp, stp_vars_t *v, int order)
{
  stp_parameter_t desc, bleed;
  int i, has_bleed;
  stp_describe_parameter(v, "InputSlot", &desc);
  stp_describe_parameter(v, "FullBleed", &bleed);
  has_bleed = bleed.is_active && bleed.p_type == STP_PARAMETER_TYPE_BOOLEAN;
  if (desc.p_type == STP_PARAMETER_TYPE_STRING_LIST && desc.is_active && desc.bounds.str &&
      stp_string_list_count(desc.bounds.str) > 0)
    {
      fprintf(fp, "*OpenUI *InputSlot/Paper Feed: PickOne\n*OPOptionHints InputSlot: \"dropdown\"\n"
	      "*OrderDependency: %d AnySetup *InputSlot\n*DefaultInputSlot: %s\n", order,
	      desc.deflt.str ? desc.deflt.str : stp_string_list_param(desc.bounds.str, 0)->name);
      for (i = 0; i < (int) stp_string_list_count(desc.bounds.str); i++)
	{
	  const stp_param_string_t *opt = stp_string_list_param(desc.bounds.str, i);
	  fprintf(fp, "*InputSlot %s/", opt->name);
	  put_escaped_text(fp, opt->text);
	  fprintf(fp, ":\t\"<</MediaClass(%s)>>setpagedevice\"\n", opt->name);
	  if (has_bleed && !strcasestr(opt->text, "borderless"))
	    {
	      char text[160];
	      snprintf(text, sizeof text, "%s, borderless", opt->text);
	      fprintf(fp, "*InputSlot %sBorderless/", opt->name);
	      put_escaped_text(fp, text);
	      fprintf(fp, ":\t\"<</MediaClass(%s)>>setpagedevice\"\n", opt->name);
	    }
	}
      fputs("*CloseUI: *InputSlot\n\n", fp);
    }
  stp_parameter_description_destroy(&desc);
  stp_parameter_description_destroy(&bleed);
}

/* Numeric driver parameters with hand-picked, named choices. The choice
   name is the driver value ('p' for '.', see rastertotirage); "None" sends
   nothing, so the printer keeps its panel setting. Emitted only when the
   driver marks the parameter active for this printer. */
static void
print_named_option(FILE *fp, stp_vars_t *v, const char *param, const char *title,
		   const char *none_text, const named_choice_t *choices, int n, int order)
{
  stp_parameter_t desc;
  int i;
  stp_describe_parameter(v, param, &desc);
  if (desc.is_active &&
      (desc.p_type == STP_PARAMETER_TYPE_INT || desc.p_type == STP_PARAMETER_TYPE_DOUBLE))
    {
      fprintf(fp, "*OpenUI *Stp%s/%s: PickOne\n*OrderDependency: %d AnySetup *Stp%s\n"
	      "*DefaultStp%s: None\n*Stp%s None/%s: \"\"\n", param, title, order, param, param, param, none_text);
      for (i = 0; i < n; i++)
	fprintf(fp, "*Stp%s %s/%s: \"\"\n", param, choices[i].name, choices[i].text);
      fprintf(fp, "*CloseUI: *Stp%s\n\n", param);
    }
  stp_parameter_description_destroy(&desc);
}

/* ESC/P2 remote "US 01": 0 = standard, 1 and 2 are higher settings; Epson's
   own driver sends 1 for heavyweight matte and photo papers. */
static const named_choice_t platen_gap_choices[] = {
  { "0", "Standard" },
  { "1", "Wide (thick papers, what Epson uses for heavyweight matte)" },
  { "2", "Wider" },
};
/* ESC/P2 remote "PH": thickness in 0.1 mm units, at most 1.6 mm; from 0.6 mm
   the printer also raises the platen gap by itself. */
static const named_choice_t paper_thickness_choices[] = {
  { "1", "0.1 mm" }, { "2", "0.2 mm" }, { "3", "0.3 mm (typical fine-art sheet)" }, { "4", "0.4 mm" },
  { "5", "0.5 mm" }, { "6", "0.6 mm (also widens the platen gap)" }, { "7", "0.7 mm" }, { "8", "0.8 mm" },
  { "9", "0.9 mm" }, { "10", "1.0 mm" }, { "11", "1.1 mm" }, { "12", "1.2 mm" }, { "13", "1.3 mm" },
  { "14", "1.4 mm" }, { "15", "1.5 mm" }, { "16", "1.6 mm (maximum)" },
};
/* ESC/P2 remote "DR 00": pause after every head pass, in seconds. */
static const named_choice_t dry_time_choices[] = {
  { "0p1", "0.1 s per pass" }, { "0p2", "0.2 s per pass" }, { "0p3", "0.3 s per pass" },
  { "0p5", "0.5 s per pass" }, { "0p7", "0.7 s per pass" }, { "1p0", "1 s per pass" },
  { "1p5", "1.5 s per pass" }, { "2p0", "2 s per pass" }, { "3p0", "3 s per pass" },
  { "5p0", "5 s per pass (long prints take much longer)" },
};

/* Softweave interleave: which row of each pass block successive passes fill
   (print-weave.c strategies). "Alternate" maps to the same zig-zag code path
   as Standard in the escp2 driver, so it is not offered twice. Printers that
   use firmware weaves get the driver's own names and texts. */
static const named_choice_t weave_texts[] = {
  { "None", "Standard (zig-zag order, driver default)" },
  { "Ascending", "Ascending (each pass fills the next row down)" },
  { "Descending", "Descending (each pass fills the next row up)" },
  { "Ascending2X", "Ascending double (even rows first, then odd rows)" },
  { "Staggered", "Staggered (neighbouring rows never printed by neighbouring passes)" },
};

static void
print_weave_option(FILE *fp, stp_vars_t *v, int order)
{
  stp_parameter_t desc;
  int i, j;
  stp_describe_parameter(v, "Weave", &desc);
  if (desc.p_type == STP_PARAMETER_TYPE_STRING_LIST && desc.is_active && desc.bounds.str &&
      stp_string_list_count(desc.bounds.str) > 1)
    {
      fprintf(fp, "*OpenUI *StpWeave/Pass Interleave: PickOne\n*OPOptionHints StpWeave: \"dropdown\"\n"
	      "*OrderDependency: %d AnySetup *StpWeave\n*DefaultStpWeave: %s\n", order,
	      desc.deflt.str ? desc.deflt.str : stp_string_list_param(desc.bounds.str, 0)->name);
      /* The software list always ends in "Staggered"; firmware-weave lists
	 (Pro models) carry Epson's own names and keep the driver's texts. */
      int software = stp_string_list_is_present(desc.bounds.str, "Staggered");
      for (i = 0; i < (int) stp_string_list_count(desc.bounds.str); i++)
	{
	  const stp_param_string_t *opt = stp_string_list_param(desc.bounds.str, i);
	  const char *text = opt->text;
	  if (software && strcmp(opt->name, "Alternate") == 0)
	    continue;
	  if (software)
	    {
	      for (j = 0; j < (int) (sizeof weave_texts / sizeof weave_texts[0]); j++)
		if (strcmp(weave_texts[j].name, opt->name) == 0)
		  text = weave_texts[j].text;
	    }
	  else if (strcmp(opt->name, "None") == 0)
	    text = "Printer default weave";
	  fprintf(fp, "*StpWeave %s/", opt->name);
	  put_escaped_text(fp, text);
	  fputs(": \"\"\n", fp);
	}
      fputs("*CloseUI: *StpWeave\n\n", fp);
    }
  stp_parameter_description_destroy(&desc);
}

int
tirage_ppd_write(FILE *fp, const char *driver, const tirage_ppd_options_t *o,
		 char *err, size_t errlen)
{
  const char *queue = o ? o->queue : NULL;
  const char *curves_dir = o ? o->curves_dir : NULL;
  const char *filter_dir = (o && o->filter_dir) ? o->filter_dir : TIRAGE_FILTER_DIR;
  const char *curves_root = (o && o->curves_root) ? o->curves_root : TIRAGE_CURVES_ROOT;
  const char *icon = (o && o->icon) ? o->icon : TIRAGE_INSTALL_ROOT "/TirageRIP.bundle/Contents/Resources/TirageRIP.icns";
  const char *pde = (o && o->pde) ? o->pde : TIRAGE_INSTALL_ROOT "/plugin/TirageRIPPDE.plugin";
  int i;
  tirage_job_t *job;
  stp_vars_t *v;
  const tirage_head_t *head;
  char *curve_names[512], *curve_texts[512];
  int ncurves = 0;
  char pathbuf[1024];

  job = tirage_job_create(driver, err, errlen);
  if (!job)
    return -1;
  v = tirage_job_vars(job);
  head = tirage_job_head(job);
  /* Installed curve sets for this queue. */
  if (!curves_dir && queue)
    {
      snprintf(pathbuf, sizeof pathbuf, "%s/%s", curves_root, queue);
      curves_dir = pathbuf;
    }
  if (curves_dir)
    {
      DIR *d = opendir(curves_dir);
      struct dirent *e;
      char *refused[512];
      int nrefused = 0, j;
      while (d && (e = readdir(d)) != NULL && ncurves < 512 && nrefused < 512)
	{
	  char base[256], clean[48], full[1024], lerr[256];
	  const char *file;
	  int dup = 0, found, have_st;
	  struct stat st;
	  tirage_curveset_t *cs = NULL;
	  if (!tirage_profile_basename(e->d_name, base, sizeof base))
	    continue;
	  tirage_curveset_sanitize_name(base, clean, sizeof clean);
	  for (j = 0; j < ncurves && !dup; j++)
	    dup = strcmp(curve_names[j], clean) == 0;
	  for (j = 0; j < nrefused && !dup; j++)
	    dup = strcmp(refused[j], clean) == 0;
	  if (dup)
	    continue;
	  /* Only profiles the filter would print through are offered. The file
	     checked is the one the filter loads for this name (.tcp, then
	     .tiragecurves, then .quad, the exact name first), so a refused .tcp
	     is not hidden behind a good .quad of the same name. A refused file
	     is reported here (the Install Profiles script shows it) and in the
	     skipped list. Its time is taken before it is read: a file changed
	     while it is checked then no longer matches the list. */
	  found = tirage_profile_locate(curves_dir, clean, full, sizeof full);
	  if (found == -1)
	    continue;   /* removed meanwhile */
	  file = strrchr(full, '/') ? strrchr(full, '/') + 1 : full;
	  have_st = stat(full, &st) == 0;
	  if (found == -2)
	    snprintf(lerr, sizeof lerr, "not readable by the print system (file permissions); "
		     "the TirageRIP watcher makes it readable within half a minute");
	  else
	    cs = tirage_curveset_load_checked(full, driver, lerr, sizeof lerr);
	  if (!cs)
	    {
	      fprintf(stderr, "tirage-genppd: skipping %s: %s\n", file, lerr);
	      if (o && o->skipped && have_st)
		put_skipped(o->skipped, file, &st, lerr);
	      refused[nrefused++] = stp_strdup(clean);
	      continue;
	    }
	  tirage_curveset_free(cs);
	  tirage_profile_basename(file, base, sizeof base);
	  curve_names[ncurves++] = stp_strdup(clean);
	  curve_texts[ncurves - 1] = stp_strdup(base);
	}
      if (d)
	closedir(d);
      for (j = 0; j < nrefused; j++)
	stp_free(refused[j]);
      /* Sort names and texts together (insertion sort; the list is short). */
      {
	int a, b;
	for (a = 1; a < ncurves; a++)
	  {
	    char *n = curve_names[a], *t = curve_texts[a];
	    for (b = a - 1; b >= 0 && strcasecmp(curve_names[b], n) > 0; b--)
	      {
		curve_names[b + 1] = curve_names[b];
		curve_texts[b + 1] = curve_texts[b];
	      }
	    curve_names[b + 1] = n;
	    curve_texts[b + 1] = t;
	  }
      }
    }

  /* ---- header ---- */
  {
    const stp_printer_t *p = stp_get_printer_by_driver(driver);
    char long_name[128];
    /* ModelName/NickName/Product must not contain parentheses (cupstestppd);
       the synthetic 600-dpi test head carries "(synthetic)" in its name. */
    {
      const char *src = stp_printer_get_long_name(p);
      size_t n = 0;
      for (; src && *src && n < sizeof long_name - 1; src++)
	if (*src != '(' && *src != ')')
	  long_name[n++] = *src;
      while (n > 0 && long_name[n - 1] == ' ')
	n--;
      long_name[n] = '\0';
    }
    char pcname[16];
    unsigned hash = 5381;
    const char *s;
    for (s = driver; *s; s++)
      hash = hash * 33 + (unsigned char) *s;
    snprintf(pcname, sizeof pcname, "TR%05u.PPD", hash % 100000);
    fputs("*PPD-Adobe: \"4.3\"\n*% TirageRIP PPD generated by tirage-genppd. GPL-2.0-or-later.\n", fp);
    fputs("*FormatVersion:\t\"4.3\"\n", fp);
    fprintf(fp, "*FileVersion:\t\"%s\"\n", TIRAGE_PPD_VERSION);
    fputs("*LanguageVersion: English\n*LanguageEncoding: UTF-8\n", fp);
    fprintf(fp, "*PCFileName:\t\"%s\"\n", pcname);
    fputs("*Manufacturer:\t\"Epson\"\n", fp);
    fprintf(fp, "*Product:\t\"(%s)\"\n", long_name);
    fprintf(fp, "*ModelName:     \"%s\"\n", long_name);
    {
      char shortnick[32];
      snprintf(shortnick, sizeof shortnick, "TirageRIP %s", long_name);   /* max 31 chars */
      fprintf(fp, "*ShortNickName: \"%s\"\n", shortnick);
    }
    fprintf(fp, "*NickName:      \"TirageRIP %s %s\"\n", TIRAGE_PPD_VERSION, long_name);
    fputs("*PSVersion:\t\"(3010.000) 0\"\n*LanguageLevel:\t\"3\"\n*ColorDevice:\tTrue\n"
	  "*DefaultColorSpace:\tRGB\n*FileSystem:\tFalse\n*Throughput:\t\"1\"\n"
	  "*LandscapeOrientation: Plus90\n*TTRasterizer:\tType42\n*cupsVersion:\t1.2\n"
	  "*cupsManualCopies: True\n", fp);
    fprintf(fp, "*cupsFilter:\t\"application/vnd.cups-raster 100 %s/rastertotirage\"\n", filter_dir);
    fprintf(fp, "*cupsFilter:\t\"application/vnd.cups-command 33 %s/commandtoepson\"\n", filter_dir);
    fputs("*cupsCommands: \"Clean PrintSelfTestPage ReportLevels\"\n", fp);
    fputs("*cupsICCProfile ../Default: \"/System/Library/ColorSync/Profiles/sRGB Profile.icc\"\n", fp);
    fputs("*APSupportsCustomColorMatching: true\n*APDefaultCustomColorMatchingProfile: sRGB\n", fp);
    /* The vendor entry in the print dialog's Color Matching pane ("TirageRIP"),
       the same arrangement QuadToneRIP's PPD makes with "QTR/QuadToneRIP".
       Selecting it tells ColorSync to leave the page alone, so the gray the
       app sends reaches the profile's curves unconverted; TiragePrint and
       QuadToneProfiler preset it (AP_ColorMatchingMode = AP_VendorColorMatching)
       when they see this entry in the queue's PPD. */
    fputs("*APCustomColorMatchingProfile: sRGB\n*APCustomColorMatchingName Tirage/TirageRIP: \"\"\n", fp);
    {
      struct stat st;
      if (icon && *icon && stat(icon, &st) == 0)
	fprintf(fp, "*APPrinterIconPath: \"%s\"\n", icon);
      /* The TirageRIP pane of the print dialog (src/pde). Only named when the
	 bundle is there, so a PPD never points at a missing plug-in. */
      if (pde && *pde && stat(pde, &st) == 0)
	fprintf(fp, "*APDialogExtension: \"%s\"\n", pde);
    }
    fprintf(fp, "*TirageVersion: \"%s\"\n*TirageDriverId: \"%s\"\n*StpDriverName:\t\"%s\"\n",
	    TIRAGE_PPD_VERSION, driver, driver);
    fprintf(fp, "*TirageRawChannels: \"%d\"\n*TirageInkset: \"%s\"\n", head->channels, head->inkset);
    fputs("*TirageSlotOrder: \"", fp);
    for (i = 0; i < head->channels; i++)
      fprintf(fp, "%s%s", i ? " " : "", head->slots[i].name);
    fprintf(fp, "\"\n*TirageInkCodes: \"%s\"\n*TirageCurvesRoot: \"%s\"\n", head->qtr_header, curves_root);
    {
      char order[256];
      fprintf(fp, "*TirageCalInkOrder: \"%s\"\n", tirage_head_qtr_order_string(head, order, sizeof order, " "));
    }
    if (queue)
      fprintf(fp, "*TirageQueue: \"%s\"\n", queue);
    fputs("\n", fp);
  }

  /* ---- options ----
     Groups become sections of the print dialog's "Printer Options" pane.
     Keywords stay stable (the filter and the app key on them); titles and
     choice texts are written for people. */
  print_page_sizes(fp, v);

  /* One pane for everything a print needs: paper feed (with the borderless
     variants), the print mode and profile, then the quality settings. The
     calibration ink is not a dialog option: Ink Calibration Mode prints the
     chart (the chart names the ink), and a single ink is a command-line
     matter (lp -o TirageCalSlot=<slot>). */
  fputs("*OpenGroup: Tirage/TirageRIP\n\n", fp);
  print_feed_option(fp, v, 10);
  /* Print modes. The keyword is ColorModel because that is what CUPS and the
     OS raster path key on; the choices set the raster format the filter gets.
     Grayscale and CMYK go through the selected profile; Ink Calibration Mode
     prints without one. (App-direct DeviceN rasters are still accepted by
     the filter when submitted with lp, they just have no dialog entry.) */
  {
    char order[256], text[160];
    tirage_head_qtr_order_string(head, order, sizeof order, " ");
    snprintf(text, sizeof text, "Ink Calibration Mode (chart selects the ink, order %s)", order);
    if (strlen(text) > PPD_TEXT_MAX)
      snprintf(text, sizeof text, "Ink Calibration Mode (chart selects the ink)");
    fputs("*OpenUI *ColorModel/Print Mode: PickOne\n*OPOptionHints ColorModel: \"radiobuttons\"\n"
	  "*OrderDependency: 2 AnySetup *ColorModel\n*DefaultColorModel: TirageGray16\n", fp);
    fputs("*ColorModel TirageGray16/16-bit Grayscale:\t\"<</cupsColorSpace 1/cupsColorOrder 0/cupsBitsPerColor 16>>setpagedevice\"\n", fp);
    fputs("*ColorModel TirageGray8/8-bit Grayscale:\t\"<</cupsColorSpace 1/cupsColorOrder 0/cupsBitsPerColor 8>>setpagedevice\"\n", fp);
    fputs("*ColorModel TirageCMYK16/CMYK:\t\"<</cupsColorSpace 6/cupsColorOrder 0/cupsBitsPerColor 16>>setpagedevice\"\n", fp);
    fputs("*ColorModel TirageCalibrate/", fp);
    put_escaped_text(fp, text);
    fputs(":\t\"<</cupsColorSpace 1/cupsColorOrder 0/cupsBitsPerColor 16>>setpagedevice\"\n", fp);
    fputs("*CloseUI: *ColorModel\n\n", fp);
  }
  /* Profile (a .tcp, .quad or .tiragecurves file; keyword kept as TirageCurveSet) */
  fputs("*OpenUI *TirageCurveSet/Profile: PickOne\n*OPOptionHints TirageCurveSet: \"dropdown\"\n"
	"*OrderDependency: 20 AnySetup *TirageCurveSet\n", fp);
  fprintf(fp, "*DefaultTirageCurveSet: %s\n", ncurves ? curve_names[0] : "None");
  fputs("*TirageCurveSet None/None (no profile installed or selected): \"\"\n", fp);
  for (i = 0; i < ncurves; i++)
    {
      fprintf(fp, "*TirageCurveSet %s/", curve_names[i]);
      put_escaped_text(fp, curve_texts[i]);
      fputs(": \"\"\n", fp);
    }
  fputs("*CloseUI: *TirageCurveSet\n*CustomTirageCurveSet True: \"\"\n"
	"*ParamCustomTirageCurveSet Name: 1 string 1 255\n\n", fp);
  /* A profile made for another resolution prints with a warning in the job
     log; lp -o TirageCurveMismatch=Abort stops the job instead. */
  /* Resolution: PPD choice names must look like NNNxMMMdpi, so the driver's
     own names go into *TirageResolutionMap lines the filter reads back.
     Choices are listed highest first and the highest is the default. When
     two driver modes share a dpi pair the first one is exposed. */
  {
    stp_parameter_t desc;
    stp_describe_parameter(v, "Resolution", &desc);
    if (desc.p_type == STP_PARAMETER_TYPE_STRING_LIST && desc.bounds.str)
      {
	int n = (int) stp_string_list_count(desc.bounds.str);
	char **choice = stp_zalloc(sizeof(char *) * (n + 1));
	long *xy = stp_zalloc(sizeof(long) * (n + 1));
	int *order = stp_zalloc(sizeof(int) * (n + 1));
	int nsel = 0, j, k;
	for (i = 0; i < n; i++)
	  {
	    const stp_param_string_t *opt = stp_string_list_param(desc.bounds.str, i);
	    stp_resolution_t x, y;
	    char name[48];
	    int dup = 0;
	    if (strcmp(opt->name, "None") == 0)
	      continue;
	    stp_set_string_parameter(v, "Resolution", opt->name);
	    stp_describe_resolution(v, &x, &y);
	    if (x == y)
	      snprintf(name, sizeof name, "%ddpi", (int) x);
	    else
	      snprintf(name, sizeof name, "%dx%ddpi", (int) x, (int) y);
	    for (j = 0; j < i; j++)
	      if (choice[j] && strcmp(choice[j], name) == 0)
		dup = 1;
	    if (dup)
	      continue;
	    choice[i] = stp_strdup(name);
	    xy[i] = (long) x * 100000L + (long) y;   /* sort key: x first, then y */
	    order[nsel++] = i;
	  }
	/* Highest first (insertion sort; the list is short). */
	for (j = 1; j < nsel; j++)
	  {
	    int cur = order[j];
	    for (k = j - 1; k >= 0 && xy[order[k]] < xy[cur]; k--)
	      order[k + 1] = order[k];
	    order[k + 1] = cur;
	  }
	/* Default: the mode QuadToneRIP's "2880" addresses (2880 x 1440, or
	   the highest mode with at most 1440 rows per inch). QTR never puts
	   2880 rows per inch down: its "super" modes double the passes at the
	   same addressing (Extra Passes here). A .quad printed at 2880 rows
	   lays down twice the ink it was linearized for. */
	int dflt = -1;
	long dflt_xy = 0;
	for (j = 0; j < nsel; j++)
	  {
	    const stp_param_string_t *opt = stp_string_list_param(desc.bounds.str, order[j]);
	    stp_resolution_t x, y;
	    stp_set_string_parameter(v, "Resolution", opt->name);
	    stp_describe_resolution(v, &x, &y);
	    if (y <= 1440 && x <= 2880 && (long) x * y > dflt_xy)
	      {
		dflt = j;
		dflt_xy = (long) x * y;
	      }
	  }
	if (dflt < 0)
	  dflt = 0;
	fputs("*OpenUI *Resolution/Resolution: PickOne\n*OPOptionHints Resolution: \"dropdown\"\n"
	      "*OrderDependency: 10 AnySetup *Resolution\n", fp);
	if (nsel)
	  fprintf(fp, "*DefaultResolution: %s\n", choice[order[dflt]]);
	for (j = 0; j < nsel; j++)
	  {
	    const stp_param_string_t *opt = stp_string_list_param(desc.bounds.str, order[j]);
	    stp_resolution_t x, y;
	    char text[160];
	    stp_set_string_parameter(v, "Resolution", opt->name);
	    stp_describe_resolution(v, &x, &y);
	    snprintf(text, sizeof text, "%s%s", opt->text,
		     j == dflt ? " (default)" : y > 1440 ? " (2x rows, about twice the ink of a standard profile)" : "");
	    fprintf(fp, "*Resolution %s/", choice[order[j]]);
	    put_escaped_text(fp, text);
	    /* The OS renders the page at HWResolution. Like QuadToneRIP, cap it
	       at 720 ppi: the driver replicates pixels to the print grid and
	       dithers there, so 2880/5760-dpi modes do not need multi-gigabyte
	       rasters. Sub-720 modes keep their native pitch. */
	    fprintf(fp, ":\t\"<</HWResolution[%d %d]>>setpagedevice\"\n",
		    x > 720 ? 720 : (int) x, y > 720 ? 720 : (int) y);
	  }
	fputs("*CloseUI: *Resolution\n", fp);
	for (j = 0; j < nsel; j++)
	  fprintf(fp, "*TirageResolutionMap: %s %s\n", choice[order[j]],
		  stp_string_list_param(desc.bounds.str, order[j])->name);
	fputs("\n", fp);
	for (i = 0; i < n; i++)
	  stp_free(choice[i]);
	stp_free(choice);
	stp_free(xy);
	stp_free(order);
	stp_clear_string_parameter(v, "Resolution");
      }
    stp_parameter_description_destroy(&desc);
  }
  /* Extra passes at the same addressing: QuadToneRIP's "super" modes. */
  {
    stp_parameter_t desc;
    stp_describe_parameter(v, "BandEnhancement", &desc);
    if (desc.is_active && desc.p_type == STP_PARAMETER_TYPE_INT)
      {
	/* The driver value is log2 of the pass multiplier (1 = 2x, 2 = 4x).
	   8x and 16x exist but are not offered: the print time grows with
	   the multiplier and 4x already takes about four times as long. */
	int hi = desc.bounds.integer.upper;
	fputs("*OpenUI *StpBandEnhancement/Extra Passes: PickOne\n*OrderDependency: 10 AnySetup *StpBandEnhancement\n"
	      "*DefaultStpBandEnhancement: None\n*StpBandEnhancement None/1x (printer default): \"\"\n", fp);
	if (hi >= 1)
	  fputs("*StpBandEnhancement 1/2x (about twice the print time): \"\"\n", fp);
	if (hi >= 2)
	  fputs("*StpBandEnhancement 2/4x (about four times the print time): \"\"\n", fp);
	fputs("*CloseUI: *StpBandEnhancement\n\n", fp);
      }
    stp_parameter_description_destroy(&desc);
  }
  print_list_option(fp, v, "PrintingDirection", "StpPrintingDirection", "Head Direction", NULL, 30);
  print_list_option(fp, v, "DitherAlgorithm", "StpDitherAlgorithm", "Dot Pattern (dither)", NULL, 30);
  /* When the rendered page goes to the printer. Spooling the whole page
     first means the printer never waits for a slow dither mid-page; sending
     as rendered means a very large page starts printing at once instead of
     after a long render, and the printer pauses whenever rendering falls
     behind. rastertotirage reads the choice (TirageStreaming). */
  fputs("*OpenUI *TirageStreaming/Start Printing: PickOne\n*OPOptionHints TirageStreaming: \"dropdown\"\n"
	"*OrderDependency: 30 AnySetup *TirageStreaming\n*DefaultTirageStreaming: Spool\n"
	"*TirageStreaming Spool/After the entire sheet is rendered and dithered: \"\"\n"
	"*TirageStreaming Immediate/Immediately, while the sheet is still rendering: \"\"\n"
	"*CloseUI: *TirageStreaming\n\n", fp);
  fputs("*CloseGroup: Tirage\n\n", fp);

  fputs("*OpenGroup: Advanced/Advanced Features\n\n", fp);
  print_named_option(fp, v, "ScanDryTime", "Dry Time per Pass", "None (printer default)",
		     dry_time_choices, sizeof dry_time_choices / sizeof dry_time_choices[0], 40);
  print_named_option(fp, v, "PlatenGap", "Platen Gap", "Printer default (panel setting)",
		     platen_gap_choices, sizeof platen_gap_choices / sizeof platen_gap_choices[0], 40);
  print_named_option(fp, v, "PaperThickness", "Paper Thickness", "Printer default (panel setting)",
		     paper_thickness_choices, sizeof paper_thickness_choices / sizeof paper_thickness_choices[0], 40);
  print_weave_option(fp, v, 40);
  fputs("*CloseGroup: Advanced\n\n", fp);
  /* Fonts (PPD requirement) */
  fputs("*DefaultFont: Courier\n"
	"*Font Courier: Standard \"(002.004S)\" Standard ROM\n"
	"*Font Courier-Bold: Standard \"(002.004S)\" Standard ROM\n"
	"*Font Courier-BoldOblique: Standard \"(002.004S)\" Standard ROM\n"
	"*Font Courier-Oblique: Standard \"(002.004S)\" Standard ROM\n"
	"*Font Helvetica: Standard \"(001.006S)\" Standard ROM\n"
	"*Font Helvetica-Bold: Standard \"(001.007S)\" Standard ROM\n"
	"*Font Times-Roman: Standard \"(001.007S)\" Standard ROM\n"
	"*Font Times-Bold: Standard \"(001.007S)\" Standard ROM\n"
	"*Font Symbol: Special \"(001.007S)\" Special ROM\n"
	"*% end of PPD\n", fp);
  for (i = 0; i < ncurves; i++)
    {
      stp_free(curve_names[i]);
      stp_free(curve_texts[i]);
    }
  tirage_job_destroy(job);
  return ferror(fp) ? -1 : 0;
}

/* Compatibility PPDs expose familiar option keywords, not another renderer.
   All capabilities and geometry still come from this backend. */
static void
compat_open(FILE *fp, const char *key, const char *title, const char *deflt)
{
  fprintf(fp, "*OpenUI *%s/%s: PickOne\n*OrderDependency: 20 AnySetup *%s\n*Default%s: %s\n",
          key, title, key, key, deflt);
}

static void
compat_choice(FILE *fp, const char *key, const char *id, const char *text)
{
  fprintf(fp, "*%s %s/", key, id);
  put_escaped_text(fp, text);
  fputs(": \"\"\n", fp);
}

static int
compat_physical(const char *name)
{
  return name && strcmp(name, "None") && strncasecmp(name, "auto", 4);
}

static void
compat_pages(FILE *fp, stp_vars_t *v)
{
  stp_parameter_t desc;
  stp_dimension_t maxw, maxh, minw, minh;
  int i, n, count = 0;
  papersize_row_t *rows;
  const char *deflt = NULL;
  stp_describe_parameter(v, "PageSize", &desc);
  stp_get_size_limit(v, &maxw, &maxh, &minw, &minh);
  n = (int) stp_string_list_count(desc.bounds.str);
  rows = stp_zalloc(sizeof(*rows) * (n + 1));
  fprintf(fp, "*VariablePaperSize: %s\n*MaxMediaWidth: \"%.6f\"\n*MaxMediaHeight: \"%.6f\"\n",
          stp_string_list_is_present(desc.bounds.str, "Custom") ? "true" : "false", maxw, maxh);
  fprintf(fp, "*CustomPageSize True: \"pop pop pop <</PageSize[5 -2 roll]/ImagingBBox null>>setpagedevice\"\n"
          "*ParamCustomPageSize Width: 1 points %.6f %.6f\n"
          "*ParamCustomPageSize Height: 2 points %.6f %.6f\n"
          "*ParamCustomPageSize WidthOffset: 3 points 0 0\n"
          "*ParamCustomPageSize HeightOffset: 4 points 0 0\n"
          "*ParamCustomPageSize Orientation: 5 int 0 0\n", minw, maxw, minh, maxh);
  for (i = 0; i < n; i++)
    {
      const stp_param_string_t *opt = stp_string_list_param(desc.bounds.str, i);
      const stp_papersize_t *ps = stp_describe_papersize(v, opt->name);
      stp_dimension_t w, h, l, r, b, t;
      if (!ps || ps->width <= 0 || ps->height <= 0 || !strcmp(opt->name, "Custom"))
        continue;
      stp_set_string_parameter(v, "PageSize", opt->name);
      stp_get_media_size(v, &w, &h);
      stp_get_imageable_area(v, &l, &r, &b, &t);
      rows[count].name = opt->name; rows[count].text = opt->text;
      rows[count].width = w; rows[count].height = h;
      rows[count].left = l; rows[count].right = r;
      rows[count].bottom = h - b; rows[count].top = h - t;
      if (desc.deflt.str && !strcmp(desc.deflt.str, opt->name)) deflt = opt->name;
      count++;
    }
  if (!deflt && count) deflt = rows[0].name;
  if (!deflt) deflt = "Custom";
  if (count)
    {
      stp_dimension_t w, h, l, r, b, t;
      stp_set_string_parameter(v, "PageSize", deflt);
      stp_get_media_size(v, &w, &h);
      stp_get_imageable_area(v, &l, &r, &b, &t);
      fprintf(fp, "*HWMargins: %.6f %.6f %.6f %.6f\n", l, h - b, w - r, t);
    }
  for (i = 0; i < 2; i++)
    {
      int j;
      const char *key = i ? "PageRegion" : "PageSize";
      compat_open(fp, key, "Paper Size", deflt);
      for (j = 0; j < count; j++)
        {
          fprintf(fp, "*%s %s/", key, rows[j].name);
          put_escaped_text(fp, rows[j].text);
          fprintf(fp, ": \"<</PageSize[%.6f %.6f]>>setpagedevice\"\n", rows[j].width, rows[j].height);
        }
      fprintf(fp, "*CloseUI: *%s\n", key);
    }
  fprintf(fp, "*DefaultImageableArea: %s\n", deflt);
  for (i = 0; i < count; i++)
    fprintf(fp, "*ImageableArea %s: \"%.6f %.6f %.6f %.6f\"\n", rows[i].name,
            rows[i].left, rows[i].bottom, rows[i].right, rows[i].top);
  fprintf(fp, "*DefaultPaperDimension: %s\n", deflt);
  for (i = 0; i < count; i++)
    fprintf(fp, "*PaperDimension %s: \"%.6f %.6f\"\n", rows[i].name, rows[i].width, rows[i].height);
  stp_free(rows);
  stp_clear_string_parameter(v, "PageSize");
  stp_parameter_description_destroy(&desc);
}

static void
compat_feeds(FILE *fp, stp_vars_t *v)
{
  stp_parameter_t desc;
  int i;
  const char *deflt = NULL;
  stp_describe_parameter(v, "InputSlot", &desc);
  for (i = 0; i < (int) stp_string_list_count(desc.bounds.str); i++)
    {
      const char *id = stp_string_list_param(desc.bounds.str, i)->name;
      if (compat_physical(id) && (!deflt || (desc.deflt.str && !strcmp(id, desc.deflt.str)))) deflt = id;
    }
  if (deflt)
    {
      compat_open(fp, "ripFeed", "Paper Feed", !strcmp(deflt, "Standard") ? "Sheet" : deflt);
      for (i = 0; i < (int) stp_string_list_count(desc.bounds.str); i++)
        {
          const stp_param_string_t *opt = stp_string_list_param(desc.bounds.str, i);
          const char *token = !strcmp(opt->name, "Standard") ? "Sheet" : opt->name;
          if (!compat_physical(opt->name)) continue;
          compat_choice(fp, "ripFeed", token, opt->text);
          fprintf(fp, "*VirageFeedMap: %s %s\n", token, opt->name);
        }
      fputs("*CloseUI: *ripFeed\n", fp);
      stp_set_string_parameter(v, "InputSlot", deflt);
    }
  stp_parameter_description_destroy(&desc);
}

typedef struct { const char *token; char *mode; int x, y, passes; } compat_mode_t;

static void
compat_resolutions(FILE *fp, stp_vars_t *v)
{
  stp_parameter_t desc, bands;
  static const struct { const char *token; int x, y, passes; } standard[] = {
    { "1440dpi", 1440, 720, 0 }, { "1441super", 1440, 720, 1 },
    { "1442x1440dpi", 1440, 1440, 0 }, { "1443x1440super", 1440, 1440, 1 },
    { "2880", 2880, 1440, 0 }, { "2881super", 2880, 1440, 1 }
  };
  compat_mode_t selected[128];
  int count = 0, i, j, can_double;
  stp_describe_parameter(v, "Resolution", &desc);
  stp_describe_parameter(v, "BandEnhancement", &bands);
  can_double = bands.is_active && bands.p_type == STP_PARAMETER_TYPE_INT && bands.bounds.integer.upper >= 1;
  for (i = 0; i < (int) (sizeof standard / sizeof standard[0]); i++)
    {
      const char *match = NULL;
      if (standard[i].passes && !can_double) continue;
      for (j = 0; j < (int) stp_string_list_count(desc.bounds.str); j++)
        {
          const char *id = stp_string_list_param(desc.bounds.str, j)->name;
          stp_resolution_t x, y;
          if (!strcmp(id, "None")) continue;
          stp_set_string_parameter(v, "Resolution", id);
          stp_describe_resolution(v, &x, &y);
          if (x == standard[i].x && y == standard[i].y) { match = id; break; }
        }
      if (!match) continue;
      selected[count].token = standard[i].token;
      selected[count].mode = stp_strdup(match);
      selected[count].x = standard[i].x; selected[count].y = standard[i].y;
      selected[count++].passes = standard[i].passes;
    }
  /* Further backend modes keep explicit native IDs, avoiding lossy DPI guesses. */
  for (j = 0; j < (int) stp_string_list_count(desc.bounds.str) && count < 128; j++)
    {
      const char *id = stp_string_list_param(desc.bounds.str, j)->name;
      stp_resolution_t x, y;
      int represented = 0;
      if (!strcmp(id, "None")) continue;
      for (i = 0; i < count; i++) if (!strcmp(selected[i].mode, id)) represented = 1;
      if (represented) continue;
      stp_set_string_parameter(v, "Resolution", id);
      stp_describe_resolution(v, &x, &y);
      if (x <= 0 || y <= 0) continue;
      selected[count].mode = stp_strdup(id); selected[count].token = selected[count].mode;
      selected[count].x = x; selected[count].y = y; selected[count++].passes = 0;
    }
  if (count)
    {
      const char *deflt = selected[0].token;
      for (i = 0; i < count; i++) if (!strcmp(selected[i].token, "2880")) deflt = "2880";
      compat_open(fp, "Resolution", "Resolution", deflt);
      for (i = 0; i < count; i++)
        {
          fprintf(fp, "*Resolution %s/%d x %d%s: \"<</HWResolution[%d %d]>>setpagedevice\"\n",
                  selected[i].token, selected[i].x, selected[i].y,
                  selected[i].passes ? " - Virage 2x passes" : "",
                  selected[i].x > 720 ? 720 : selected[i].x, selected[i].y > 720 ? 720 : selected[i].y);
        }
      fputs("*CloseUI: *Resolution\n", fp);
      for (i = 0; i < count; i++)
        {
          fprintf(fp, "*TirageResolutionMap: %s %s\n*VirageBandEnhancementMap: %s %d\n",
                  selected[i].token, selected[i].mode, selected[i].token, selected[i].passes);
          stp_free(selected[i].mode);
        }
    }
  stp_clear_string_parameter(v, "Resolution");
  stp_parameter_description_destroy(&desc);
  stp_parameter_description_destroy(&bands);
}

int
tirage_ppd_write_qtr(FILE *fp, const char *driver, const tirage_ppd_options_t *o,
                     char *err, size_t errlen)
{
  FILE *native = NULL, *out = NULL;
  tirage_job_t *job = NULL;
  const tirage_head_t *head;
  stp_vars_t *v;
  const stp_printer_t *printer;
  char line[8192]; int i, ch, rc = -1;
  native = tmpfile(); out = tmpfile();
  if (!native || !out) { snprintf(err, errlen, "Cannot create PPD staging files"); goto done; }
  if (tirage_ppd_write(native, driver, o, err, errlen)) goto done;
  job = tirage_job_create(driver, err, errlen);
  if (!job) goto done;
  v = tirage_job_vars(job); head = tirage_job_head(job);
  printer = stp_get_printer_by_driver(driver);
  fprintf(out, "*PPD-Adobe: \"4.3\"\n*%% VirageRIP Light compatibility option metadata\n*%%Inks %s\n"
          "*FormatVersion: \"4.3\"\n*FileVersion: \"%s\"\n*LanguageVersion: English\n"
          "*LanguageEncoding: UTF-8\n*PCFileName: \"Virage.ppd\"\n*Manufacturer: \"VirageRIP Light\"\n"
          "*ModelName: \"%s\"\n*NickName: \"VirageRIP Light %s\"\n*ShortNickName: \"VirageRIP Light\"\n"
          "*Product: \"(%s)\"\n*PSVersion: \"(3010.000) 0\"\n*LanguageLevel: \"3\"\n"
          "*ColorDevice: True\n*DefaultColorSpace: RGB\n*FileSystem: False\n"
          "*LandscapeOrientation: Plus90\n*TTRasterizer: Type42\n"
          "*VirageUsage: \"GUI metadata; normalize selections for virage-print\"\n"
          "*VirageCompatibility: \"qtr-options-v1\"\n*TirageDriverId: \"%s\"\n*StpDriverName: \"%s\"\n",
          head->qtr_header, TIRAGE_PPD_VERSION, driver, stp_printer_get_long_name(printer),
          stp_printer_get_long_name(printer), driver, driver);
  /* Set the default physical path before computing its real imageable areas. */
  { FILE *discard = tmpfile();
    if (!discard) { snprintf(err, errlen, "Cannot stage feed options"); goto done; }
    compat_feeds(discard, v); fclose(discard); }
  compat_pages(out, v);
  fputs("*OpenGroup: MAIN/Basic settings\n", out);
  print_list_option(out, v, "MediaType", "MediaType", "Media Type", NULL, 20);
  compat_feeds(out, v);
  compat_resolutions(out, v);
  compat_open(out, "ripBlack", "Black Ink", "Installed");
  compat_choice(out, "ripBlack", "Installed", "Installed black configuration");
  { char probe_error[256];
    if (!tirage_job_set_black_position(job, "Photo", probe_error, sizeof probe_error))
      compat_choice(out, "ripBlack", "Photo", "Photo Black");
    if (!tirage_job_set_black_position(job, "Matte", probe_error, sizeof probe_error))
      compat_choice(out, "ripBlack", "Matte", "Matte Black");
    if (tirage_job_set_black_position(job, "Installed", err, errlen)) goto done;
  }
  fputs("*CloseUI: *ripBlack\n", out);
  compat_open(out, "ripSpeed", "Speed", "hispeed");
  compat_choice(out, "ripSpeed", "hispeed", "Bi-directional");
  compat_choice(out, "ripSpeed", "lospeed", "Uni-directional");
  fputs("*CloseUI: *ripSpeed\n", out);
  print_list_option(out, v, "DitherAlgorithm", "stpDither", "Dither Algorithm", NULL, 20);
  fputs("*CloseGroup: MAIN\n*OpenGroup: RIP/VirageRIP Settings\n", out);
  compat_open(out, "ColorModel", "Print Mode", "QTRIP16");
  fputs("*ColorModel QTRIP/Profile grayscale - 8-bit raster: \"<</cupsColorSpace 1/cupsColorOrder 0/cupsBitsPerColor 8>>setpagedevice\"\n"
        "*ColorModel QTRIP16/Profile grayscale - 16-bit raster: \"<</cupsColorSpace 1/cupsColorOrder 0/cupsBitsPerColor 16>>setpagedevice\"\n"
        "*ColorModel QTCAL/RGB ink-separation calibration: \"<</cupsColorSpace 1/cupsColorOrder 0/cupsBitsPerColor 16>>setpagedevice\"\n", out);
  fputs("*CloseUI: *ColorModel\n", out);
  for (i = 1; i <= 3; i++)
    {
      char key[32], title[48];
      snprintf(key, sizeof key, "ripCurve%d", i); snprintf(title, sizeof title, "Curve %d", i);
      compat_open(out, key, title, "-"); compat_choice(out, key, "-", "None");
      rewind(native);
      while (fgets(line, sizeof line, native))
        if (!strncmp(line, "*TirageCurveSet ", 16) && strncmp(line + 16, "None/", 5))
          fprintf(out, "*%s %s", key, line + 16);
      fprintf(out, "*CloseUI: *%s\n", key);
    }
  fputs("*CloseGroup: RIP\n", out);
  rewind(native);
  while (fgets(line, sizeof line, native))
    if (!strncmp(line, "*DefaultFont:", 13) || !strncmp(line, "*Font ", 6)) fputs(line, out);
  if (ferror(out)) { snprintf(err, errlen, "Failed to stage compatibility PPD"); goto done; }
  rewind(out);
  while (fgets(line, sizeof line, out))
    {
      if (!strncmp(line, "*DefaultstpDither:", 18))
        { fputs("*DefaultstpDither: Ordered\n", fp); continue; }
      for (i = 0; line[i]; i++)
        { ch = (unsigned char) line[i]; fputc(ch == '\t' ? ' ' : ch, fp); }
    }
  if (ferror(fp)) { snprintf(err, errlen, "Failed to write compatibility PPD"); goto done; }
  rc = 0;
done:
  if (job) tirage_job_destroy(job);
  if (native) fclose(native);
  if (out) fclose(out);
  return rc;
}
