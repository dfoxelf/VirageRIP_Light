/*
 *
 *   Dump the per-printer options for the OpenPrinting database
 *
 *   Copyright 2000 Robert Krawitz (rlk@alum.mit.edu)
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

#ifdef HAVE_CONFIG_H
#include <config.h>
#endif
#include <stdio.h>
#include <stdlib.h>
#include <gutenprint/gutenprint.h>
#include <string.h>

int
main(int argc, char **argv)
{
  int i;
  (void)argc;
  (void)argv;

#ifdef _WIN32
  {
    const char *configured = getenv("STP_DATA_PATH");
    if (!configured || !*configured)
      {
        char xml_path[32768];
        if (tirage_windows_datadir(xml_path, sizeof xml_path) < 0 || stp_set_datadir(xml_path) < 0)
          {
            fputs("Cannot find XML catalog beside the executable. Set STP_DATA_PATH to the xml directory.\n", stderr);
            return 1;
          }
      }
  }
#endif
  if (stp_init() != 0)
    {
      fputs("Cannot initialize the XML printer catalog.\n", stderr);
      return 1;
    }
  for (i = 0; i < stp_printer_model_count(); i++)
    {
      const stp_printer_t *p = stp_get_printer_by_index(i);
      if (strcmp(stp_printer_get_family(p), "ps") &&
	  strcmp(stp_printer_get_family(p), "raw"))
	printf("%d %s %s\n", stp_printer_get_model(p),
	       stp_printer_get_family(p), stp_printer_get_driver(p));
    }
  return 0;
}
