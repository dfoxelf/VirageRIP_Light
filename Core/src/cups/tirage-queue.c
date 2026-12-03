/*
 * tirage-queue — create and maintain TirageRIP print queues (the QuadToneRIP
 * quadinstall/quadcurves role).
 *
 *   tirage-queue create --name Q --driver ID --uri URI [--location TEXT]
 *   tirage-queue install-curves Q FILE.tcp|FILE.quad|FILE.tiragecurves...
 *   tirage-queue refresh-ppd Q
 *   tirage-queue list [Q] [--json]
 *   tirage-queue remove Q [--keep-curves]
 *
 * Queues are created with lpadmin (an admin user can do this without sudo on
 * macOS). Curve sets live in <CurvesRoot>/<Q>/; the PPD lists them.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifdef HAVE_CONFIG_H
#include <notify.h>
#include <config.h>
#endif
#include <tirage/tirage.h>
#include <tirage/tirage-ppd.h>
#include <gutenprint/escp2-api.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <ctype.h>
#include <dirent.h>
#include <unistd.h>
#include <errno.h>
#include <sys/stat.h>
#include <getopt.h>

#define PPD_DIR "/etc/cups/ppd"

static const char *curves_root = TIRAGE_CURVES_ROOT;
static const char *filter_dir = TIRAGE_FILTER_DIR;
static const char *icon = NULL;
static const char *datadir = NULL;

static int
valid_queue_name(const char *q)
{
  size_t i;
  if (!q || !*q || strlen(q) > 127)
    return 0;
  for (i = 0; q[i]; i++)
    if (!isalnum((unsigned char) q[i]) && q[i] != '_' && q[i] != '-' && q[i] != '.')
      return 0;
  return 1;
}

static int
run(const char *cmd)
{
  int rc;
  fprintf(stderr, "tirage-queue: %s\n", cmd);
  rc = system(cmd);
  return rc == 0 ? 0 : -1;
}

/* Value of a *Key: "value" line in a PPD file, or NULL. */
static char *
ppd_attr_value(const char *path, const char *key)
{
  FILE *fp = fopen(path, "r");
  char line[1024];
  char prefix[128];
  char *out = NULL;
  if (!fp)
    return NULL;
  snprintf(prefix, sizeof prefix, "*%s:", key);
  while (fgets(line, sizeof line, fp))
    if (strncmp(line, prefix, strlen(prefix)) == 0)
      {
	char *p = line + strlen(prefix);
	char *q;
	while (*p == ' ' || *p == '\t')
	  p++;
	if (*p == '"')
	  p++;
	q = p + strlen(p);
	while (q > p && (q[-1] == '\n' || q[-1] == '\r' || q[-1] == '"' || q[-1] == ' '))
	  *--q = '\0';
	out = stp_strdup(p);
	break;
      }
  fclose(fp);
  return out;
}

static char *
queue_driver(const char *queue)
{
  char path[512];
  char *d;
  snprintf(path, sizeof path, "%s/%s.ppd", PPD_DIR, queue);
  d = ppd_attr_value(path, "TirageDriverId");
  if (!d)
    fprintf(stderr, "tirage-queue: %s is not a TirageRIP queue (no *TirageDriverId in %s)\n", queue, path);
  return d;
}

/* Writes the queue's PPD to `out`, and the list of the profiles it leaves
   out to <folder>/.profiles-skipped for the print dialog pane. The list is
   written beside its place and renamed over it: the pane never reads half
   of one, and a list the root watcher wrote last is replaced by a user's
   refresh too (the folder is writable by everyone, the file is not). */
static int
write_ppd_for(const char *queue, const char *driver, const char *out)
{
  tirage_ppd_options_t o;
  FILE *fp = fopen(out, "w");
  char err[256], skipped[600], tmp[620];
  int rc = 0;
  if (!fp)
    {
      fprintf(stderr, "tirage-queue: cannot write %s\n", out);
      return -1;
    }
  memset(&o, 0, sizeof o);
  o.queue = queue;
  o.curves_root = curves_root;
  o.filter_dir = filter_dir;
  o.icon = icon;
  snprintf(skipped, sizeof skipped, "%s/%s/%s", curves_root, queue, TIRAGE_PROFILES_SKIPPED);
  snprintf(tmp, sizeof tmp, "%s.%d", skipped, (int) getpid());
  o.skipped = fopen(tmp, "w");
  if (!o.skipped)
    fprintf(stderr, "tirage-queue: cannot write %s: %s\n", tmp, strerror(errno));
  if (tirage_ppd_write(fp, driver, &o, err, sizeof err) < 0)
    {
      fprintf(stderr, "tirage-queue: %s\n", err);
      rc = -1;
    }
  fclose(fp);
  if (o.skipped)
    {
      if (fclose(o.skipped) != 0 || rc < 0 || chmod(tmp, 0644) != 0 || rename(tmp, skipped) != 0)
	{
	  if (rc == 0)
	    fprintf(stderr, "tirage-queue: cannot write %s: %s\n", skipped, strerror(errno));
	  unlink(tmp);
	}
    }
  return rc;
}

static void write_install_script(const char *queue);

static int
ensure_curves_dir(const char *queue)
{
  char path[512];
  struct stat st;
  snprintf(path, sizeof path, "%s/%s", curves_root, queue);
  if (stat(path, &st) == 0)
    return 0;
  if (mkdir(path, 0777) < 0)
    {
      fprintf(stderr, "tirage-queue: cannot create %s: %s\n", path, strerror(errno));
      return -1;
    }
  chmod(path, 0777);
  write_install_script(queue);
  return 0;
}

/* A double-clickable script in the queue's profile folder, so a file
   dropped in with the Finder can be made visible without a Terminal. */
static void
write_install_script(const char *queue)
{
  char path[600];
  FILE *fp;
  snprintf(path, sizeof path, "%s/%s/Install Profiles.command", curves_root, queue);
  fp = fopen(path, "w");
  if (!fp)
    return;
  fprintf(fp,
	  "#!/bin/sh\n"
	  "# TirageRIP: double-click after adding .tcp, .quad or .tiragecurves files to\n"
	  "# this folder, so the print dialog's Profile popup for queue %s lists them.\n"
	  "# (A background watcher does the same within half a minute.)\n"
	  "Q='%s'\n"
	  "T='%s/tirage-queue'\n"
	  "echo \"TirageRIP: refreshing the profile list of $Q ...\"\n"
	  "\"$T\" refresh-ppd \"$Q\" && \"$T\" list \"$Q\"\n"
	  "echo; echo 'Done. Press return to close this window.'; read _\n",
	  queue, queue, TIRAGE_FILTER_DIR);
  fclose(fp);
  chmod(path, 0755);
}

/* The watcher compares this stamp with the folder's modification time. */
static void
write_stamp(const char *queue)
{
  char path[600];
  FILE *fp;
  snprintf(path, sizeof path, "%s/%s/.profiles-stamp", curves_root, queue);
  fp = fopen(path, "w");
  if (fp)
    fclose(fp);
  chmod(path, 0666);
}

/* True when the PPD at `path` offers `choice` for `key`: a *Key choice line,
   or for a Custom. value a *CustomKey declaration. A choice the new PPD
   dropped (a paper size no longer listed, a profile removed) is not put
   back as the queue's default. */
static int
ppd_offers(const char *path, const char *key, const char *choice)
{
  FILE *fp = fopen(path, "r");
  char line[1024], want[256];
  size_t n;
  int found = 0;
  if (!fp)
    return 1;   /* cannot tell: leave it to lpadmin, as before */
  if (strncmp(choice, "Custom.", 7) == 0)
    snprintf(want, sizeof want, "*Custom%s True", key);
  else
    snprintf(want, sizeof want, "*%s %s", key, choice);
  n = strlen(want);
  while (!found && fgets(line, sizeof line, fp))
    found = strncmp(line, want, n) == 0 && (line[n] == '/' || line[n] == ':');
  fclose(fp);
  return found;
}

/* Re-apply the *Default choices of the installed PPD after a regeneration
   so the user's per-queue settings survive, where the new PPD still offers
   them. */
static void
reapply_defaults(const char *queue, const char *old_ppd_copy, const char *new_ppd)
{
  FILE *fp = fopen(old_ppd_copy, "r");
  char line[1024];
  const char *keys[] = { "Resolution", "MediaType", "InputSlot", "PageSize", "ColorModel",
			 "TirageCurveSet", "TirageCalSlot", "TirageBlackPosition", "TirageStreaming",
			 "TirageCurveMismatch", NULL };
  if (!fp)
    return;
  while (fgets(line, sizeof line, fp))
    {
      int i;
      if (strncmp(line, "*Default", 8) != 0)
	continue;
      for (i = 0; keys[i]; i++)
	{
	  size_t n = strlen(keys[i]);
	  if (strncmp(line + 8, keys[i], n) == 0 && line[8 + n] == ':')
	    {
	      char *v = line + 9 + n, *e;
	      char cmd[512];
	      while (*v == ' ' || *v == '\t')
		v++;
	      e = v + strlen(v);
	      while (e > v && isspace((unsigned char) e[-1]))
		*--e = '\0';
	      if (*v && strcmp(v, "None") != 0 && ppd_offers(new_ppd, keys[i], v))
		{
		  snprintf(cmd, sizeof cmd, "lpadmin -p '%s' -o '%s=%s' >/dev/null 2>&1", queue, keys[i], v);
		  system(cmd);
		}
	    }
	}
      if (strncmp(line + 8, "Stp", 3) == 0)
	{
	  char *colon = strchr(line + 8, ':');
	  if (colon)
	    {
	      char key[64], cmd[512];
	      char *v = colon + 1, *e;
	      size_t kn = (size_t) (colon - (line + 8));
	      if (kn < sizeof key)
		{
		  memcpy(key, line + 8, kn);
		  key[kn] = '\0';
		  while (*v == ' ' || *v == '\t')
		    v++;
		  e = v + strlen(v);
		  while (e > v && isspace((unsigned char) e[-1]))
		    *--e = '\0';
		  if (*v && strcmp(v, "None") != 0 && ppd_offers(new_ppd, key, v))
		    {
		      snprintf(cmd, sizeof cmd, "lpadmin -p '%s' -o '%s=%s' >/dev/null 2>&1", queue, key, v);
		      system(cmd);
		    }
		}
	    }
	}
    }
  fclose(fp);
}

static int cmd_list(const char *only, int json);

/* True when the queue has a job printing or waiting (lpstat -o lists every
   job that is not completed). Replacing a queue's PPD while it prints makes
   cupsd restart the job from the beginning, which ejects the sheet, so a
   refresh is deferred until the queue is idle. */
static int
queue_busy(const char *queue)
{
  char cmd[600], line[512];
  FILE *fp;
  int busy = 0;
  snprintf(cmd, sizeof cmd, "lpstat -o '%s' 2>/dev/null", queue);
  fp = popen(cmd, "r");
  if (!fp)
    return 0;
  while (fgets(line, sizeof line, fp))
    if (line[0] && line[0] != '\n')
      busy = 1;
  pclose(fp);
  return busy;
}

/* Modification time with sub-second resolution, so a file changed in the
   same second as the last refresh is still seen. */
static double
mtime_of(const struct stat *st)
{
  return (double) st->st_mtimespec.tv_sec + (double) st->st_mtimespec.tv_nsec / 1e9;
}

/* Newest modification time in a profile folder: the folder itself (entries
   added or removed) or any file in it (a file overwritten under the same
   name changes no folder time). */
static double
folder_latest_mtime(const char *dir)
{
  struct stat st;
  DIR *d;
  struct dirent *e;
  char path[1100];
  double latest = 0;
  if (stat(dir, &st) == 0)
    latest = mtime_of(&st);
  d = opendir(dir);
  while (d && (e = readdir(d)) != NULL)
    {
      if (e->d_name[0] == '.' || strcmp(e->d_name, "Install Profiles.command") == 0)
	continue;
      snprintf(path, sizeof path, "%s/%s", dir, e->d_name);
      if (stat(path, &st) == 0 && mtime_of(&st) > latest)
	latest = mtime_of(&st);
    }
  if (d)
    closedir(d);
  return latest;
}

/* Replace /etc/cups/ppd/<queue>.ppd with a new file without going through
   lpadmin, so cupsd sees no printer modification and a job that is printing
   goes on. cupsd reads the file afresh for every PPD request and every job,
   and the printer's own settings (lpoptions) stay as they are. The copy is
   written beside the original and renamed over it, so a reader never sees a
   partial file. Needs root (the launchd watcher). */
static int
replace_ppd_in_place(const char *queue, const char *newfile)
{
  char dst[600], tmp[620], buf[65536];
  struct stat st;
  FILE *in, *out;
  size_t n;
  snprintf(dst, sizeof dst, "%s/%s.ppd", PPD_DIR, queue);
  snprintf(tmp, sizeof tmp, "%s.tirage-new", dst);
  if (stat(dst, &st) != 0)
    return -1;
  in = fopen(newfile, "rb");
  out = in ? fopen(tmp, "wb") : NULL;
  if (!in || !out)
    {
      if (in) fclose(in);
      return -1;
    }
  while ((n = fread(buf, 1, sizeof buf, in)) > 0)
    if (fwrite(buf, 1, n, out) != n)
      {
	fclose(in); fclose(out); unlink(tmp);
	return -1;
      }
  fclose(in);
  if (fclose(out) != 0)
    {
      unlink(tmp);
      return -1;
    }
  chmod(tmp, st.st_mode & 07777);
  if (chown(tmp, st.st_uid, st.st_gid) != 0 || rename(tmp, dst) != 0)
    {
      unlink(tmp);
      return -1;
    }
  /* What cupsd posts after lpadmin: PrintCore reloads the printer's PPD in
     running applications, so their next print dialog lists the new file. */
  notify_post("com.apple.printerListChange");
  return 0;
}

/* Returns 0 when the PPD was refreshed, 2 when the queue is busy and the
   refresh is left to the root watcher (the stamp is left alone, so
   refresh-all --if-changed retries every 30 s), -1 on error.

   A busy queue (a job printing or waiting) is never touched with lpadmin:
   cupsd restarts the active job from the beginning when a printer's PPD is
   replaced that way, which ejects the sheet. As root the file is replaced in
   place instead; as a user the refresh is deferred to the watcher. */
static int
refresh_ppd(const char *queue)
{
  char *driver = queue_driver(queue);
  char tmp[512], old[512], cmd[1024];
  int rc, busy;
  if (!driver)
    return -1;
  /* A queue added from System Settings with the generic PPD has no
     profile folder yet: make it, so the Finder route works from the start. */
  if (ensure_curves_dir(queue) < 0)
    {
      stp_free(driver);
      return -1;
    }
  /* "Install Profiles.command" runs this as the user, who can fix their own
     hand-dropped files the same way (see cmd_refresh_all). */
  {
    char dir[512];
    snprintf(dir, sizeof dir, "%s/%s", curves_root, queue);
    tirage_profiles_make_readable(dir, stdout);
  }
  busy = queue_busy(queue);
  if (busy && geteuid() != 0)
    {
      fprintf(stderr, "tirage-queue: %s has a job printing or waiting, so its Profile popup is not refreshed by this "
	      "command (that would restart the print). The background watcher updates the list within 30 s, "
	      "printing or not; a profile already in the folder prints with -o TirageCurveSet=NAME meanwhile.\n", queue);
      stp_free(driver);
      return 2;
    }
  snprintf(tmp, sizeof tmp, "/tmp/tirage-%s-%d.ppd", queue, (int) getpid());
  snprintf(old, sizeof old, "/tmp/tirage-%s-%d-old.ppd", queue, (int) getpid());
  snprintf(cmd, sizeof cmd, "cp '%s/%s.ppd' '%s'", PPD_DIR, queue, old);
  system(cmd);
  if (write_ppd_for(queue, driver, tmp) < 0)
    {
      stp_free(driver);
      return -1;
    }
  if (busy)
    {
      rc = replace_ppd_in_place(queue, tmp);
      if (rc == 0)
	{
	  fprintf(stderr, "tirage-queue: %s is printing; PPD replaced in place (no lpadmin, the job goes on)\n", queue);
	  write_install_script(queue);
	  write_stamp(queue);
	}
      else
	fprintf(stderr, "tirage-queue: %s is printing and the PPD could not be replaced in place\n", queue);
    }
  else
    {
      snprintf(cmd, sizeof cmd, "lpadmin -p '%s' -P '%s'", queue, tmp);
      rc = run(cmd);
      if (rc == 0)
	{
	  reapply_defaults(queue, old, tmp);
	  write_install_script(queue);
	  write_stamp(queue);
	}
    }
  unlink(tmp);
  unlink(old);
  stp_free(driver);
  return rc;
}

/* Every TirageRIP queue; with if_changed only those whose profile folder
   changed since the last refresh (what the launchd watcher runs). */
static int
cmd_refresh_all(int if_changed)
{
  DIR *d = opendir(PPD_DIR);
  struct dirent *e;
  int rc = 0, seen = 0;
  if (!d)
    {
      fprintf(stderr, "tirage-queue: cannot read %s\n", PPD_DIR);
      return 1;
    }
  while ((e = readdir(d)) != NULL)
    {
      size_t n = strlen(e->d_name);
      char queue[256], path[512], dir[512], stamp[600], *version;
      struct stat ss;
      int r, fixed;
      if (n < 5 || strcmp(e->d_name + n - 4, ".ppd") != 0)
	continue;
      snprintf(queue, sizeof queue, "%.*s", (int) (n - 4), e->d_name);
      snprintf(path, sizeof path, "%s/%s", PPD_DIR, e->d_name);
      version = ppd_attr_value(path, "TirageVersion");
      if (!version)
	continue;
      stp_free(version);
      seen++;
      snprintf(dir, sizeof dir, "%s/%s", curves_root, queue);
      snprintf(stamp, sizeof stamp, "%s/.profiles-stamp", dir);
      /* Every pass, changed folder or not: a profile dropped in by hand with
         owner-only permissions stops jobs ("no profile") because the CUPS
         filter runs as its own user. The watcher runs as root and fixes it;
         this also repairs files that were already there. Adding read bits
         changes no folder time, so it never re-triggers the watcher. */
      fixed = tirage_profiles_make_readable(dir, stdout);
      /* A file it just made readable may be in the skipped list as
         unreadable, from a refresh run by a user who could not read it.
         The pane trusts that entry until the file's modification time
         changes, which a permission change does not do: check the folder
         again. */
      if (if_changed && fixed <= 0 && stat(stamp, &ss) == 0 && folder_latest_mtime(dir) <= mtime_of(&ss))
	continue;
      r = refresh_ppd(queue);
      if (r == 0)
	printf("refreshed %s\n", queue);
      else if (r == 2)
	printf("deferred %s (queue busy)\n", queue);
      else
	rc = 1;
    }
  closedir(d);
  if (!seen)
    fputs("tirage-queue: no TirageRIP queues\n", stderr);
  return rc;
}

static int
cmd_create(const char *queue, const char *driver, const char *uri, const char *location)
{
  char tmp[512], cmd[2048];
  int rc;
  if (!valid_queue_name(queue) || !driver || !uri)
    {
      fputs("tirage-queue: create needs --name (letters, digits, - _ .), --driver and --uri\n", stderr);
      return 2;
    }
  if (!stp_get_printer_by_driver(driver))
    {
      fprintf(stderr, "tirage-queue: unknown driver %s\n", driver);
      return 1;
    }
  if (ensure_curves_dir(queue) < 0)
    return 1;
  snprintf(tmp, sizeof tmp, "/tmp/tirage-%s-%d.ppd", queue, (int) getpid());
  if (write_ppd_for(queue, driver, tmp) < 0)
    return 1;
  snprintf(cmd, sizeof cmd, "lpadmin -p '%s' -P '%s' -v '%s' -E%s%s%s", queue, tmp, uri,
	   location ? " -L '" : "", location ? location : "", location ? "'" : "");
  rc = run(cmd);
  unlink(tmp);
  if (rc == 0)
    {
      snprintf(cmd, sizeof cmd, "cupsenable '%s' >/dev/null 2>&1; cupsaccept '%s' >/dev/null 2>&1", queue, queue);
      system(cmd);
      printf("created queue %s (%s) at %s; curves in %s/%s\n", queue, driver, uri, curves_root, queue);
    }
  return rc ? 1 : 0;
}

/* Driver resolution name behind the queue's *DefaultResolution choice. */
static char *
queue_default_resolution(const char *queue)
{
  char path[512], line[1024], choice[64] = "";
  FILE *fp;
  char *out = NULL;
  snprintf(path, sizeof path, "%s/%s.ppd", PPD_DIR, queue);
  fp = fopen(path, "r");
  if (!fp)
    return NULL;
  while (fgets(line, sizeof line, fp))
    if (sscanf(line, "*DefaultResolution: %63s", choice) == 1)
      break;
  if (*choice)
    {
      rewind(fp);
      while (fgets(line, sizeof line, fp))
	{
	  char c[64], d[64];
	  if (sscanf(line, "*TirageResolutionMap: %63s %63s", c, d) == 2 && strcmp(c, choice) == 0)
	    {
	      out = stp_strdup(d);
	      break;
	    }
	}
    }
  fclose(fp);
  return out;
}

static int
cmd_install(const char *queue, int nfiles, char **files, const char *resolution, const char *media,
	    const char *black, const char *label)
{
  char *driver = queue_driver(queue);
  char *queue_res = NULL;
  int i, installed = 0;
  char err[256];
  if (!driver)
    return 1;
  if (!resolution)
    {
      queue_res = queue_default_resolution(queue);
      resolution = queue_res;
      if (resolution)
	fprintf(stderr, "tirage-queue: recording the queue's default resolution %s in imported sets\n", resolution);
    }
  if (ensure_curves_dir(queue) < 0)
    return 1;
  for (i = 0; i < nfiles; i++)
    {
      const char *f = files[i], *base = strrchr(f, '/');
      char dest[512];
      size_t n;
      int copy_verbatim = 0;
      tirage_curveset_t *cs = NULL;
      const tirage_head_t *head;
      base = base ? base + 1 : f;
      n = strlen(base);
      /* .tcp and .quad are installed as they are (the filter reads them
	 directly); .tiragecurves is re-serialized. Everything is linted
	 against the queue's printer first. */
      copy_verbatim = (n > 4 && strcasecmp(base + n - 4, ".tcp") == 0) ||
		      (n > 5 && strcasecmp(base + n - 5, ".quad") == 0);
      if (!copy_verbatim && !(n > 13 && strcmp(base + n - 13, ".tiragecurves") == 0))
	{
	  fprintf(stderr, "tirage-queue: %s: not a .tcp, .quad or .tiragecurves file\n", f);
	  continue;
	}
      cs = tirage_curveset_load_for(f, driver, err, sizeof err);
      if (cs && strcmp(cs->driver, driver) != 0)
	{
	  snprintf(err, sizeof err, "made for %s, queue is %s", cs->driver, driver);
	  tirage_curveset_free(cs);
	  cs = NULL;
	}
      if (cs && copy_verbatim && (resolution || media || black || label) && n > 5 &&
	  strcasecmp(base + n - 5, ".quad") == 0)
	fprintf(stderr, "tirage-queue: %s: a .quad is installed as it is; --resolution/--media/--black/--label are not recorded (use tirage-curves import-quad to make a .tiragecurves)\n", f);
      if (!cs)
	{
	  fprintf(stderr, "tirage-queue: %s: %s\n", f, err);
	  continue;
	}
      head = tirage_head_find(driver, cs->raw_channels);
      if (!head || tirage_curveset_validate(cs, head, err, sizeof err) < 0)
	{
	  fprintf(stderr, "tirage-queue: %s: %s\n", f, head ? err : "no matching head");
	  tirage_curveset_free(cs);
	  continue;
	}
      if (copy_verbatim)
	{
	  const char *ext = strrchr(base, '.');
	  FILE *in = fopen(f, "rb"), *out;
	  snprintf(dest, sizeof dest, "%s/%s/%s%s", curves_root, queue, cs->name, ext ? ext : "");
	  out = in ? fopen(dest, "wb") : NULL;
	  if (!in || !out)
	    fprintf(stderr, "tirage-queue: cannot copy %s to %s\n", f, dest);
	  else
	    {
	      char buf[65536];
	      size_t got;
	      while ((got = fread(buf, 1, sizeof buf, in)) > 0)
		fwrite(buf, 1, got, out);
	      chmod(dest, 0644);
	      printf("installed %s -> %s\n", cs->name, dest);
	      installed++;
	    }
	  if (in) fclose(in);
	  if (out) fclose(out);
	}
      else
	{
	  snprintf(dest, sizeof dest, "%s/%s/%s.tiragecurves", curves_root, queue, cs->name);
	  if (tirage_curveset_write_file(cs, dest) < 0)
	    fprintf(stderr, "tirage-queue: cannot write %s\n", dest);
	  else
	    {
	      chmod(dest, 0644);
	      printf("installed %s -> %s\n", cs->name, dest);
	      installed++;
	    }
	}
      tirage_curveset_free(cs);
    }
  stp_free(driver);
  stp_free(queue_res);
  if (installed)
    {
      int r = refresh_ppd(queue);
      if (r < 0)
	return 1;
      if (r == 0)
	{
	  printf("Profile popup of %s now lists:\n", queue);
	  cmd_list(queue, 0);
	  printf("(Reopen the print dialog to see the new list.)\n");
	}
    }
  return installed ? 0 : 1;
}

static int
cmd_list(const char *only, int json)
{
  DIR *d = opendir(PPD_DIR);
  struct dirent *e;
  int first = 1;
  if (!d)
    {
      fprintf(stderr, "tirage-queue: cannot read %s\n", PPD_DIR);
      return 1;
    }
  if (json)
    printf("[");
  while ((e = readdir(d)) != NULL)
    {
      size_t n = strlen(e->d_name);
      char queue[256], path[512], cdir[512];
      char *driver, *version;
      DIR *cd;
      struct dirent *ce;
      int firstc = 1;
      if (n < 5 || strcmp(e->d_name + n - 4, ".ppd") != 0)
	continue;
      snprintf(queue, sizeof queue, "%.*s", (int) (n - 4), e->d_name);
      if (only && strcmp(only, queue) != 0)
	continue;
      snprintf(path, sizeof path, "%s/%s", PPD_DIR, e->d_name);
      version = ppd_attr_value(path, "TirageVersion");
      if (!version)
	continue;
      driver = ppd_attr_value(path, "TirageDriverId");
      if (json)
	printf("%s{\"queue\":\"%s\",\"driver\":\"%s\",\"version\":\"%s\",\"curves\":[", first ? "" : ",",
	       queue, driver ? driver : "", version);
      else
	printf("%s  (%s, TirageRIP %s)\n", queue, driver ? driver : "?", version);
      first = 0;
      snprintf(cdir, sizeof cdir, "%s/%s", curves_root, queue);
      cd = opendir(cdir);
      while (cd && (ce = readdir(cd)) != NULL)
	{
	  char base[128];
	  if (tirage_profile_basename(ce->d_name, base, sizeof base))
	    {
	      const char *ext = strrchr(ce->d_name, '.');
	      if (json)
		printf("%s{\"name\":\"%s\",\"file\":\"%s\"}", firstc ? "" : ",", base, ce->d_name);
	      else
		printf("    %s  (%s)\n", base, ext ? ext + 1 : "");
	      firstc = 0;
	    }
	}
      if (cd)
	closedir(cd);
      if (json)
	printf("]}");
      stp_free(driver);
      stp_free(version);
    }
  closedir(d);
  if (json)
    printf("]\n");
  return 0;
}

static int
cmd_remove(const char *queue, int keep)
{
  char cmd[1024];
  int rc;
  if (!valid_queue_name(queue))
    return 2;
  snprintf(cmd, sizeof cmd, "lpadmin -x '%s'", queue);
  rc = run(cmd);
  if (!keep)
    {
      snprintf(cmd, sizeof cmd, "rm -rf '%s/%s'", curves_root, queue);
      run(cmd);
    }
  return rc ? 1 : 0;
}

int
main(int argc, char **argv)
{
  static struct option longopts[] = {
    {"name", 1, 0, 'n'}, {"driver", 1, 0, 'd'}, {"uri", 1, 0, 'u'}, {"location", 1, 0, 'L'},
    {"resolution", 1, 0, 'r'}, {"media", 1, 0, 'm'}, {"black", 1, 0, 'b'}, {"label", 1, 0, 'l'},
    {"json", 0, 0, 'j'}, {"keep-curves", 0, 0, 'k'}, {"curves-root", 1, 0, 'R'},
    {"filter-dir", 1, 0, 'F'}, {"icon", 1, 0, 'I'}, {"datadir", 1, 0, 'D'}, {"if-changed", 0, 0, 'Z'}, {0, 0, 0, 0}
  };
  const char *cmd, *name = NULL, *driver = NULL, *uri = NULL, *location = NULL;
  const char *resolution = NULL, *media = NULL, *black = NULL, *label = NULL;
  int if_changed = 0;
  int json = 0, keep = 0, c;
  if (argc < 2)
    {
      fputs("usage: tirage-queue create|install-curves|refresh-ppd|refresh-all [--if-changed]|list|remove ...\n", stderr);
      return 2;
    }
  cmd = argv[1];
  optind = 2;
  while ((c = getopt_long(argc, argv, "n:d:u:jk", longopts, NULL)) != -1)
    switch (c)
      {
      case 'n': name = optarg; break;
      case 'd': driver = optarg; break;
      case 'u': uri = optarg; break;
      case 'L': location = optarg; break;
      case 'r': resolution = optarg; break;
      case 'm': media = optarg; break;
      case 'b': black = optarg; break;
      case 'l': label = optarg; break;
      case 'j': json = 1; break;
      case 'k': keep = 1; break;
      case 'Z': if_changed = 1; break;
      case 'R': curves_root = optarg; break;
      case 'F': filter_dir = optarg; break;
      case 'I': icon = optarg; break;
      case 'D': datadir = optarg; break;
      default: return 2;
      }
  if (strcmp(cmd, "list") != 0 && tirage_init(datadir) < 0)
    {
      fputs("tirage-queue: cannot initialise the print core\n", stderr);
      return 1;
    }
  if (strcmp(cmd, "create") == 0)
    return cmd_create(name, driver, uri, location);
  if (strcmp(cmd, "install-curves") == 0)
    {
      if (optind >= argc)
	{
	  fputs("usage: tirage-queue install-curves QUEUE FILE... [--resolution R] [--media M] [--black B] [--label L]\n", stderr);
	  return 2;
	}
      return cmd_install(argv[optind], argc - optind - 1, argv + optind + 1, resolution, media, black, label);
    }
  if (strcmp(cmd, "refresh-all") == 0)
    return cmd_refresh_all(if_changed);
  if (strcmp(cmd, "refresh-ppd") == 0)
    {
      int r = optind < argc ? refresh_ppd(argv[optind]) : -1;
      return r < 0 ? 1 : 0;   /* a deferred refresh (2) is not a failure */
    }
  if (strcmp(cmd, "list") == 0)
    return cmd_list(optind < argc ? argv[optind] : NULL, json);
  if (strcmp(cmd, "remove") == 0)
    return optind < argc ? cmd_remove(argv[optind], keep) : 2;
  fputs("usage: tirage-queue create|install-curves|refresh-ppd|refresh-all [--if-changed]|list|remove ...\n", stderr);
  return 2;
}
