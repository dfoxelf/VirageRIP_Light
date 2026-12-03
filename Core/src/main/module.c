/*
 *
 *   Gutenprint module registry — static, single-library build.
 *
 *   Copyright 2002 Roger Leigh (rleigh@debian.org)
 *   TirageRIP changes 2026: the libltdl/dlopen loader was removed; the two
 *   modules this fork ships (the escp2 family driver and the traditional
 *   color module) are linked statically and registered from a fixed table.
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
#include <gutenprint/gutenprint.h>
#include "gutenprint-internal.h"
#include <gutenprint/gutenprint-intl-internal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/param.h>

static void module_list_freefunc(void *item);
static int stp_module_register(stp_module_t *module);

extern stp_module_t print_escp2_LTX_stp_module_data;
extern stp_module_t color_traditional_LTX_stp_module_data;

/*
 * The statically linked modules.  The family module must come first:
 * registering it parses printers/<family>.xml, which needs the "printdef"
 * XML parser that stpi_init_printer() registered before stp_module_load().
 */
static stp_module_t *static_modules[] =
  {
    &print_escp2_LTX_stp_module_data,
    &color_traditional_LTX_stp_module_data,
    NULL
  };

static stp_list_t *module_list = NULL;


/*
 * Callback for removing a module from stp_module_list.
 */
static void
module_list_freefunc(void *item /* module to remove */)
{
  stp_module_t *module = (stp_module_t *) item;
  if (module && module->fini) /* Call the module exit function */
    module->fini();
}


/*
 * Register all statically linked modules.  Return nonzero on failure.
 */
int stp_module_load(void)
{
  static int module_list_is_initialised = 0; /* Is the module list initialised? */
  int i = 0;

  if (!module_list_is_initialised)
    {
      if (!(module_list = stp_list_create()))
	return 1;
      stp_list_set_freefunc(module_list, module_list_freefunc);
      module_list_is_initialised = 1;
    }

  while (static_modules[i])
    {
      stp_module_register(static_modules[i]);
      i++;
    }
  return 0;
}


/*
 * Unload all modules and clean up.
 */
int
stp_module_exit(void)
{
  /* destroy the module list (modules unloaded by callback) */
  if (module_list)
    stp_list_destroy(module_list);
  return 0;
}


/*
 * Find all modules in a given class.
 */
stp_list_t *
stp_module_get_class(stp_module_class_t class /* Module class */)
{
  stp_list_t *list;                           /* List to return */
  stp_list_item_t *ln;                        /* Module to check*/

  list = stp_list_create(); /* No freefunc, so it can be destroyed
			       without unloading any modules! */
  if (!list)
    return NULL;

  ln = stp_list_get_start(module_list);
  while (ln)
    {
      /* Add modules of the same class to our list */
      if (((stp_module_t *) stp_list_item_get_data(ln))->class == class)
	stp_list_item_create(list, NULL, stp_list_item_get_data(ln));
      ln = stp_list_item_next(ln);
    }
  return list;
}


/*
 * Open a module by file name.  Dynamic loading is not supported in this
 * build; kept so the public API stays intact.
 */
int
stp_module_open(const char *modulename /* Module filename */)
{
  stp_deprintf(STP_DBG_MODULE,
	       "stp-module: dynamic loading unsupported, ignoring %s\n",
	       modulename ? modulename : "(null)");
  return 1;
}


/*
 * Register a loaded module.
 */
static int stp_module_register(stp_module_t *module /* Module to register */)
{
  /* Add to the module list */
  if (stp_list_item_create(module_list, NULL, module))
    return 1;

  if (module->class == STP_MODULE_CLASS_FAMILY)
    {
      char buf[MAXPATHLEN+1];
      (void) snprintf(buf, MAXPATHLEN, "printers/%s.xml", module->name);
      stp_deprintf(STP_DBG_MODULE, "stp-module: attempting to load: %s\n", buf);
      stp_xml_parse_file_named(buf);
    }
  stp_deprintf(STP_DBG_MODULE, "stp-module: register: %s\n", module->name);
  return 0;
}


/*
 * Initialise all loaded modules
 */
int stp_module_init(void)
{
  stp_list_item_t *module_item; /* Module list pointer */
  stp_module_t *module;         /* Module to initialise */

  module_item = stp_list_get_start(module_list);
  while (module_item)
    {
      module = (stp_module_t *) stp_list_item_get_data(module_item);
      if (module)
	{
	  stp_deprintf(STP_DBG_MODULE, "stp-module-init: %s\n", module->name);
	  /* Initialise module */
	  if (module->init && module->init())
	    {
	      stp_deprintf(STP_DBG_MODULE,
			   "stp-module-init: %s: Module init failed\n",
			   module->name);
	    }
	}
      module_item = stp_list_item_next(module_item);
    }
  stpi_find_duplicate_printers();
  return 0;
}


/*
 * Close a module.
 */
int
stp_module_close(stp_list_item_t *module /* Module to close */)
{
  return stp_list_item_destroy(module_list, module);
}
