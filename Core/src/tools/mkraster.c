/*
 * mkraster — build a CUPS raster file from a PGM/PPM for filter tests.
 *   mkraster --input IMG --output OUT.ras --dpi X[xY] --page WxH(pt)
 *            [--cspace W|K|RGB|CMYK|DEVN] [--bits 8|16] [--media NAME]
 *            [--slot NAME] [--offset X,Y(pt)] [--channels N (DEVN)]
 * The page raster is white/zero except where the image is placed.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <cups/raster.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <getopt.h>

static int
pnm_token(FILE *fp, char *buf, size_t n)
{
  int c; size_t i = 0;
  while ((c = fgetc(fp)) != EOF)
    {
      if (c == '#') { while (c != EOF && c != '\n') c = fgetc(fp); continue; }
      if (c == ' ' || c == '\t' || c == '\n' || c == '\r') { if (i) break; continue; }
      if (i < n - 1) buf[i++] = (char) c;
    }
  buf[i] = '\0';
  return i > 0;
}

int
main(int argc, char **argv)
{
  static struct option lo[] = {
    {"input", 1, 0, 'i'}, {"output", 1, 0, 'o'}, {"dpi", 1, 0, 'r'}, {"page", 1, 0, 'p'},
    {"cspace", 1, 0, 'c'}, {"bits", 1, 0, 'b'}, {"media", 1, 0, 'm'}, {"slot", 1, 0, 's'},
    {"offset", 1, 0, 'f'}, {"channels", 1, 0, 'n'}, {0, 0, 0, 0}
  };
  const char *in = NULL, *out = NULL, *cspace = "W", *media = "", *slot = "";
  int xdpi = 360, ydpi = 360, bits = 8, channels = 1, c;
  double pw = 612, ph = 792, ox = 0, oy = 0;
  FILE *fp; char tok[64];
  int iw, ih, imax, ich;
  unsigned char *img;
  cups_page_header2_t h;
  cups_raster_t *ras;
  int fd, y;
  unsigned char *line;
  size_t bpp;

  while ((c = getopt_long(argc, argv, "i:o:", lo, NULL)) != -1)
    switch (c)
      {
      case 'i': in = optarg; break;
      case 'o': out = optarg; break;
      case 'r': if (sscanf(optarg, "%dx%d", &xdpi, &ydpi) < 2) ydpi = xdpi; break;
      case 'p': sscanf(optarg, "%lfx%lf", &pw, &ph); break;
      case 'c': cspace = optarg; break;
      case 'b': bits = atoi(optarg); break;
      case 'm': media = optarg; break;
      case 's': slot = optarg; break;
      case 'f': sscanf(optarg, "%lf,%lf", &ox, &oy); break;
      case 'n': channels = atoi(optarg); break;
      default: fputs("usage: mkraster --input IMG --output OUT.ras [--dpi X] [--page WxH] [--cspace W|K|RGB|CMYK|DEVN] [--bits 8|16] [--media M] [--slot S] [--offset X,Y] [--channels N]\n", stderr); return 2;
      }
  if (!in || !out) { fputs("mkraster: --input and --output required\n", stderr); return 2; }
  fp = fopen(in, "rb");
  if (!fp || !pnm_token(fp, tok, sizeof tok)) { fputs("mkraster: bad input\n", stderr); return 1; }
  ich = strcmp(tok, "P6") == 0 ? 3 : 1;
  pnm_token(fp, tok, sizeof tok); iw = atoi(tok);
  pnm_token(fp, tok, sizeof tok); ih = atoi(tok);
  pnm_token(fp, tok, sizeof tok); imax = atoi(tok);
  {
    size_t n = (size_t) iw * ih * ich * (imax > 255 ? 2 : 1);
    img = malloc(n);
    if (fread(img, 1, n, fp) != n) { fputs("mkraster: short image\n", stderr); return 1; }
  }
  fclose(fp);

  memset(&h, 0, sizeof h);
  strncpy(h.MediaType, media, sizeof h.MediaType - 1);
  strncpy(h.MediaClass, slot, sizeof h.MediaClass - 1);
  h.HWResolution[0] = xdpi; h.HWResolution[1] = ydpi;
  h.PageSize[0] = (unsigned) pw; h.PageSize[1] = (unsigned) ph;
  h.cupsPageSizeName[0] = '\0';
  h.cupsWidth = (unsigned) (pw * xdpi / 72.0 + 0.5);
  h.cupsHeight = (unsigned) (ph * ydpi / 72.0 + 0.5);
  h.cupsBitsPerColor = bits;
  h.cupsColorOrder = CUPS_ORDER_CHUNKED;
  h.NumCopies = 1;
  if (strcmp(cspace, "W") == 0) { h.cupsColorSpace = CUPS_CSPACE_W; h.cupsNumColors = 1; }
  else if (strcmp(cspace, "K") == 0) { h.cupsColorSpace = CUPS_CSPACE_K; h.cupsNumColors = 1; }
  else if (strcmp(cspace, "RGB") == 0) { h.cupsColorSpace = CUPS_CSPACE_RGB; h.cupsNumColors = 3; }
  else if (strcmp(cspace, "CMYK") == 0) { h.cupsColorSpace = CUPS_CSPACE_CMYK; h.cupsNumColors = 4; }
  else if (strcmp(cspace, "DEVN") == 0) { h.cupsColorSpace = CUPS_CSPACE_DEVICE1 + channels - 1; h.cupsNumColors = channels; }
  else { fputs("mkraster: unknown cspace\n", stderr); return 2; }
  h.cupsBitsPerPixel = bits * h.cupsNumColors;
  h.cupsBytesPerLine = (h.cupsWidth * h.cupsBitsPerPixel + 7) / 8;
  h.cupsCompression = 0;
  bpp = h.cupsBitsPerPixel / 8;

  fd = open(out, O_WRONLY | O_CREAT | O_TRUNC, 0644);
  ras = cupsRasterOpen(fd, CUPS_RASTER_WRITE);
  if (!ras || !cupsRasterWriteHeader2(ras, &h)) { fputs("mkraster: cannot write header\n", stderr); return 1; }
  line = malloc(h.cupsBytesPerLine);
  {
    int x0 = (int) (ox * xdpi / 72.0 + 0.5), y0 = (int) (oy * ydpi / 72.0 + 0.5);
    int white = (h.cupsColorSpace == CUPS_CSPACE_W || h.cupsColorSpace == CUPS_CSPACE_RGB) ? 0xff : 0x00;
    for (y = 0; y < (int) h.cupsHeight; y++)
      {
	int iy = y - y0, x;
	memset(line, white, h.cupsBytesPerLine);
	if (iy >= 0 && iy < ih)
	  for (x = 0; x < iw && x0 + x < (int) h.cupsWidth; x++)
	    {
	      unsigned char *dst = line + (size_t) (x0 + x) * bpp;
	      int ch;
	      for (ch = 0; ch < (int) h.cupsNumColors; ch++)
		{
		  int sch = ich == 3 ? (ch < 3 ? ch : 0) : 0;
		  unsigned v;   /* 16-bit sample of the source */
		  if (imax > 255)
		    v = (img[((size_t) iy * iw + x) * ich * 2 + sch * 2] << 8) | img[((size_t) iy * iw + x) * ich * 2 + sch * 2 + 1];
		  else
		    v = img[((size_t) iy * iw + x) * ich + sch] * 257u;
		  if (h.cupsColorSpace == CUPS_CSPACE_K || h.cupsColorSpace == CUPS_CSPACE_CMYK ||
		      h.cupsColorSpace >= CUPS_CSPACE_DEVICE1)
		    v = 65535 - v;   /* ink demand: dark source = more ink */
		  if (h.cupsColorSpace == CUPS_CSPACE_CMYK && ch < 3)
		    v = 0;           /* K only */
		  if (h.cupsColorSpace >= CUPS_CSPACE_DEVICE1 && ch != 0)
		    v = 0;           /* DEVN: slot 0 only */
		  if (bits == 16)
		    {
		      unsigned short s = (unsigned short) v;
		      memcpy(dst + ch * 2, &s, 2);
		    }
		  else
		    dst[ch] = (unsigned char) (v >> 8);
		}
	    }
	cupsRasterWritePixels(ras, line, h.cupsBytesPerLine);
      }
  }
  cupsRasterClose(ras);
  close(fd);
  fprintf(stderr, "mkraster: %ux%u px, %s %d-bit, %u bytes/line\n", h.cupsWidth, h.cupsHeight, cspace, bits, h.cupsBytesPerLine);
  return 0;
}
