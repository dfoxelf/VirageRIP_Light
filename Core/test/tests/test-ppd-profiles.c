/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * Windows port contributions; original authorship and license notices follow.
 */

/* Windows adaptation, 2026-11-14. See docs/windows/PORT_CHANGES.txt. */
/*
 * test-ppd-profiles.c — the profile list of a queue's PPD: which files of a
 * profile folder the PPD offers, and the skipped list (TIRAGE_PROFILES_SKIPPED)
 * that tells the print dialog pane which files the driver refuses and why.
 * Usage: test-ppd-profiles FIXTURES
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <tirage/tirage.h>
#include <tirage/tirage-ppd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/stat.h>

static int fails = 0;
#define CHECK(cond, ...) do { if (!(cond)) { fails++; fprintf(stderr, "FAIL %s:%d: ", __FILE__, __LINE__); \
  fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); } } while (0)

static char dir[1024];

static void
put(const char *name, const char *text)
{
  char path[1200];
  FILE *fp;
  snprintf(path, sizeof path, "%s/%s", dir, name);
  fp = fopen(path, "w");
  CHECK(fp != NULL, "write %s", path);
  if (fp)
    {
      fputs(text, fp);
      fclose(fp);
    }
}

static void
copy(const char *from, const char *name)
{
  char path[1200], buf[65536];
  FILE *in = fopen(from, "rb"), *out;
  size_t n;
  snprintf(path, sizeof path, "%s/%s", dir, name);
  out = in ? fopen(path, "wb") : NULL;
  CHECK(in && out, "copy %s to %s", from, path);
  while (in && out && (n = fread(buf, 1, sizeof buf, in)) > 0)
    fwrite(buf, 1, n, out);
  if (in)
    fclose(in);
  if (out)
    fclose(out);
}

/* The skipped list's time field for a file of the folder. */
static void
stamp(const char *name, char *out, size_t len)
{
  char path[1200];
  struct stat st;
  snprintf(path, sizeof path, "%s/%s", dir, name);
  if (stat(path, &st) == 0)
#ifdef _WIN32
    snprintf(out, len, "%lld.%09ld", (long long) st.st_mtime, 0L);
#else
    snprintf(out, len, "%lld.%09ld", (long long) st.st_mtimespec.tv_sec, (long) st.st_mtimespec.tv_nsec);
#endif
  else
    snprintf(out, len, "(no file)");
}

#define MAXLINES 32
static char list_file[MAXLINES][256], list_time[MAXLINES][64], list_reason[MAXLINES][512];
static int list_fields[MAXLINES], nlist;

static void
read_list(const char *path)
{
  FILE *fp = fopen(path, "r");
  char line[1024];
  CHECK(fp != NULL, "the skipped list was written");
  nlist = 0;
  while (fp && nlist < MAXLINES && fgets(line, sizeof line, fp))
    {
      char *rest = line, *p;
      const char *f;
      line[strcspn(line, "\n")] = '\0';
      list_fields[nlist] = 1;
      for (p = line; *p; p++)
	list_fields[nlist] += *p == '\t';
      f = strsep(&rest, "\t");
      snprintf(list_file[nlist], sizeof list_file[0], "%s", f);
      f = rest ? strsep(&rest, "\t") : "";
      snprintf(list_time[nlist], sizeof list_time[0], "%s", f);
      snprintf(list_reason[nlist], sizeof list_reason[0], "%s", rest ? rest : "");
      nlist++;
    }
  if (fp)
    fclose(fp);
}

static int
listed(const char *name)
{
  int i;
  for (i = 0; i < nlist; i++)
    if (strcmp(list_file[i], name) == 0)
      return i;
  return -1;
}

/* `name` is in the list with three fields, its current time and a reason
   containing `why`. */
static void
check_refused(const char *name, const char *why)
{
  char now[64];
  int i = listed(name);
  CHECK(i >= 0, "%s is in the skipped list", name);
  if (i < 0)
    return;
  stamp(name, now, sizeof now);
  CHECK(list_fields[i] == 3, "%s: %d fields", name, list_fields[i]);
  CHECK(strcmp(list_time[i], now) == 0, "%s: listed time %s, the file has %s", name, list_time[i], now);
  CHECK(strstr(list_reason[i], why) != NULL, "%s: reason \"%s\" does not contain \"%s\"", name, list_reason[i], why);
}

int
main(int argc, char **argv)
{
  const char *fx = argc > 1 ? argv[1] : "test/fixtures";
  const char *tmpdir = getenv("TMPDIR");
  char root[1024], gray[1200], quad[1200], path[1200], ppdpath[1200], listpath[1200], err[256], line[1024];
#ifdef _WIN32
  int root_user = 1, choices = 0, offered_gray = 0, offered_old = 0;
  puts("SKIP: POSIX unreadable-mode check; Windows uses ACL permissions");
#else
  int root_user = geteuid() == 0, choices = 0, offered_gray = 0, offered_old = 0;
#endif
  tirage_ppd_options_t o;
  tirage_curveset_t *cs;
  FILE *fp;

  if (tirage_init(NULL) < 0)
    {
      fputs("test-ppd-profiles: cannot initialise the core\n", stderr);
      return 1;
    }
  snprintf(root, sizeof root, "%s/tirage-ppd-profiles-XXXXXX", tmpdir && *tmpdir ? tmpdir : "/tmp");
  if (!mkdtemp(root))
    {
      perror("test-ppd-profiles: mkdtemp");
      return 1;
    }
  snprintf(dir, sizeof dir, "%s/Q", root);
  mkdir(dir, 0777);
  snprintf(gray, sizeof gray, "%s/v2-gray.tcp", fx);
  snprintf(quad, sizeof quad, "%s/Fixture Old.quad", fx);

  /* accepted */
  copy(gray, "Fixture Gray.tcp");
  copy(quad, "Fixture Old.quad");
  put("Notes.txt", "not a profile\n");
  /* refused, one file for each reason a print stops with today */
  put("Other Printer.tcp", "{\"version\":2,\"name\":\"Other\",\"mode\":\"grayscale\",\"device\":{\"driver\":\"escp2-9880\"},"
      "\"inputs\":{\"Gray\":{\"K\":[0,65535]}}}");
  put("Bad Name.tcp", "{\"version\":2,\"name\":\"3 Bad\",\"mode\":\"grayscale\",\"device\":{\"driver\":\"escp2-p800\"},"
      "\"inputs\":{\"Gray\":{\"K\":[0,65535]}}}");
  put("No Channels.tcp", "{\"version\":2,\"name\":\"NoChannels\",\"mode\":\"cmyk\",\"device\":{\"driver\":\"escp2-p800\"},"
      "\"inputs\":{\"Black\":{\"K\":[0,65535]},\"Cyan\":{\"C\":[0,65535]},\"Magenta\":{\"M\":[0,65535]},"
      "\"Yellow\":{\"Y\":[0,65535]}}}");
  put("Orange Ink.quad", "## QuadToneRIP K,C,M,Y,LC,LM,LK,LLK,OR\n# K Curve\n0\n");
  /* A .tiragecurves made for another printer loads; the filter refuses it
     only once it prints (tirage_job_set_curveset). The PPD's check is the
     filter's. */
  cs = tirage_curveset_load_for(quad, "escp2-9880", err, sizeof err);
  CHECK(cs != NULL, "the fixture quad loads for the 9880: %s", err);
  snprintf(path, sizeof path, "%s/Other Printer XML.tiragecurves", dir);
  CHECK(cs && tirage_curveset_write_file(cs, path) == 0, "write a .tiragecurves for the 9880");
  if (cs)
    tirage_curveset_free(cs);
  cs = tirage_curveset_load_for(path, "escp2-p800", err, sizeof err);
  CHECK(cs != NULL, "a .tiragecurves for another printer loads unchecked: %s", err);
  if (cs)
    tirage_curveset_free(cs);
  cs = tirage_curveset_load_checked(path, "escp2-p800", err, sizeof err);
  CHECK(!cs && strstr(err, "made for escp2-9880, this queue is escp2-p800"), "the checked load refuses it: %s",
	cs ? "(loaded)" : err);
  if (cs)
    tirage_curveset_free(cs);
  cs = tirage_curveset_load_checked(path, "escp2-9880", err, sizeof err);
  CHECK(cs != NULL, "the checked load takes it for its own printer: %s", err);
  if (cs)
    tirage_curveset_free(cs);
  /* One name, two files: the filter loads Dup.tcp, so Dup is refused although
     Dup.quad is fine; a file named exactly like the keyword comes before one
     whose name only cleans up to it. */
  put("Dup.tcp", "not json\n");
  copy(quad, "Dup.quad");
  copy(gray, "Twin Name.tcp");
  put("Twin_Name.quad", "not a quad\n");
  /* Reasons quote the file's own bytes: a tab and invalid UTF-8, and a
     character cut in two by the 40-byte quote. */
  put("Binary.quad", "\xff\xfe\tbad\n");
  put("Text.quad", "Gr\xc3\xbc\xc3\x9f" "e" "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" "\xc3\xa9\n");
  /* Saved with owner-only permissions by someone else: whoever refreshes
     cannot read it (root can, so the case needs a user) */
  if (!root_user)
    {
      copy(quad, "Locked.quad");
      snprintf(path, sizeof path, "%s/Locked.quad", dir);
      chmod(path, 0);
    }

  snprintf(ppdpath, sizeof ppdpath, "%s/Q.ppd", root);
  snprintf(listpath, sizeof listpath, "%s/%s", dir, TIRAGE_PROFILES_SKIPPED);
  memset(&o, 0, sizeof o);
  o.queue = "Q";
  o.curves_root = root;
  o.skipped = fopen(listpath, "w");
  fp = fopen(ppdpath, "w");
  CHECK(fp && o.skipped, "outputs open");
  if (!fp || !o.skipped)
    return 1;
  CHECK(tirage_ppd_write(fp, "escp2-p800", &o, err, sizeof err) == 0, "PPD written: %s", err);
  fclose(fp);
  fclose(o.skipped);

  /* the PPD offers None and the two accepted profiles, nothing else */
  fp = fopen(ppdpath, "r");
  while (fp && fgets(line, sizeof line, fp))
    if (strncmp(line, "*TirageCurveSet ", 16) == 0)
      {
	choices++;
	offered_gray += strncmp(line + 16, "Fixture_Gray/", 13) == 0;
	offered_old += strncmp(line + 16, "Fixture_Old/", 12) == 0;
      }
  if (fp)
    fclose(fp);
  CHECK(choices == 3 && offered_gray && offered_old, "PPD choices: %d (None, Fixture_Gray, Fixture_Old expected)", choices);

  /* the skipped list: every refused file, its time and the reason */
  read_list(listpath);
  check_refused("Other Printer.tcp", "made for escp2-9880, this queue is escp2-p800");
  check_refused("Bad Name.tcp", "name \"3 Bad\" is not valid");
  check_refused("No Channels.tcp", "a cmyk profile needs a channels block");
  check_refused("Orange Ink.quad", "no head of escp2-p800 covers the quad channels");
  check_refused("Other Printer XML.tiragecurves", "made for escp2-9880, this queue is escp2-p800");
  check_refused("Dup.tcp", "");
  check_refused("Twin_Name.quad", "not a .quad curve file");
  check_refused("Binary.quad", "(first line: ?? bad)");
  check_refused("Text.quad", "(first line: Gr\xc3\xbc\xc3\x9f" "e");
  check_refused("Text.quad", "x?)");
  if (!root_user)
    check_refused("Locked.quad", "not readable by the print system");
  CHECK(listed("Dup.quad") < 0 && listed("Twin Name.tcp") < 0, "a file behind another of the same name is not listed");
  CHECK(listed("Fixture Gray.tcp") < 0 && listed("Fixture Old.quad") < 0 && listed("Notes.txt") < 0,
	"accepted and non-profile files are not listed");
  CHECK(nlist == (root_user ? 9 : 10), "%d lines in the skipped list", nlist);

  if (!root_user)
    {
      snprintf(path, sizeof path, "%s/Locked.quad", dir);
      chmod(path, 0644);
    }
#ifndef _WIN32
  snprintf(line, sizeof line, "rm -rf '%s'", root);
  if (system(line) != 0)
    fprintf(stderr, "test-ppd-profiles: could not remove %s\n", root);
#else
  printf("Test artifacts retained in %s\n",root);
#endif
  if (fails)
    fprintf(stderr, "test-ppd-profiles: %d check(s) failed\n", fails);
  else
    puts("test-ppd-profiles: OK");
  return fails ? 1 : 0;
}
