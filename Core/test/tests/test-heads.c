/* test-heads.c — the generated head registry must match the live driver. */
#include <gutenprint/gutenprint.h>
#include <tirage/tirage-heads.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int
main(void)
{
  int i, failures = 0, checked = 0;
  stp_init();
  for (i = 0; i < tirage_head_count; i++)
    {
      const tirage_head_t *h = &tirage_heads[i];
      const stp_printer_t *printer;
      stp_vars_t *v;
      stp_parameter_t desc;
      char buf[16];
      int j;
      if (!h->supported)
	continue;
      printer = stp_get_printer_by_driver(h->driver);
      if (!printer)
	{
	  printf("FAIL %s: unknown driver\n", h->driver);
	  failures++;
	  continue;
	}
      v = stp_vars_create_copy(stp_printer_get_defaults(printer));
      stp_set_string_parameter(v, "InkSet", "custom");
      stp_set_string_parameter(v, "InputImageType", "Raw");
      snprintf(buf, sizeof buf, "%d", h->channels);
      stp_set_string_parameter(v, "RawChannels", buf);
      stp_describe_parameter(v, "RawChannelNames", &desc);
      if (desc.p_type != STP_PARAMETER_TYPE_STRING_LIST || !desc.bounds.str ||
	  stp_string_list_count(desc.bounds.str) != h->channels)
	{
	  printf("FAIL %s/%s: driver reports %d raw channel names, registry has %d\n",
		 h->driver, h->inkset,
		 desc.bounds.str ? (int) stp_string_list_count(desc.bounds.str) : -1,
		 h->channels);
	  failures++;
	}
      else
	{
	  for (j = 0; j < h->channels; j++)
	    {
	      const char *name = stp_string_list_param(desc.bounds.str, j)->name;
	      if (strcmp(name, h->slots[j].name) != 0)
		{
		  printf("FAIL %s/%s slot %d: driver %s, registry %s\n",
			 h->driver, h->inkset, j, name, h->slots[j].name);
		  failures++;
		}
	    }
	}
      stp_parameter_description_destroy(&desc);
      stp_vars_destroy(v);
      checked++;
    }
  printf("test-heads: %d heads checked, %d failures\n", checked, failures);
  return failures ? 1 : 0;
}
