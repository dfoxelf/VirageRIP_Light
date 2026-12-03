/*
 *   Internationalization stubs for the TirageRIP CUPS programs.
 *
 *   TirageRIP ships no message catalogs: stp_i18n_load() finds nothing,
 *   stp_i18n_lookup() returns the message unchanged and stp_i18n_printf()
 *   prints it verbatim.  The API shape of Gutenprint's i18n.h is kept so
 *   genppd.c and the raster filter compile unchanged.
 *
 *   Copyright 2008 Michael R Sweet (original interface)
 *
 *   This program is free software; you can redistribute it and/or modify it
 *   under the terms of the GNU General Public License as published by the Free
 *   Software Foundation; either version 2 of the License, or (at your option)
 *   any later version.
 *
 *   This program is distributed in the hope that it will be useful, but
 *   WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY
 *   or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
 *   for more details.
 *
 *   You should have received a copy of the GNU General Public License
 *   along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

#include "i18n.h"
#include <config.h>
#include <stdio.h>
#include <stdarg.h>

const stp_string_list_t *
stp_i18n_load(const char *locale)
{
  (void) locale;
  return NULL;
}

const char *
stp_i18n_lookup(const stp_string_list_t *po, const char *message)
{
  (void) po;
  return message;
}

void
stp_i18n_printf(const stp_string_list_t *po, const char *message, ...)
{
  va_list ap;
  (void) po;
  va_start(ap, message);
  vfprintf(stderr, message, ap);
  va_end(ap);
}
