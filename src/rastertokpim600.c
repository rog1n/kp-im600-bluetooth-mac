// Filtro CUPS: converte raster (cinza 8 bits, 203 dpi) em TSPL para a KP-IM600.
#include <cups/cups.h>
#include <cups/ppd.h>
#include <cups/raster.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static volatile sig_atomic_t canceled = 0;
static void on_term(int s) { (void)s; canceled = 1; }

static const char *choice(ppd_file_t *ppd, const char *name, const char *def) {
  ppd_choice_t *c = ppd ? ppdFindMarkedChoice(ppd, name) : NULL;
  return c ? c->choice : def;
}

static int blank(const unsigned char *row, unsigned n) {
  for (unsigned i = 0; i < n; i++) if (row[i] != 0xFF) return 0;
  return 1;
}

int main(int argc, char *argv[]) {
  if (argc < 6 || argc > 7) { fprintf(stderr, "ERROR: uso: %s job user title copies options [file]\n", argv[0]); return 1; }
  int fd = 0;
  if (argc == 7 && (fd = open(argv[6], O_RDONLY)) < 0) { perror("ERROR: arquivo"); return 1; }
  struct sigaction sa = {0}; sa.sa_handler = on_term; sigaction(SIGTERM, &sa, NULL);

  ppd_file_t *ppd = getenv("PPD") ? ppdOpenFile(getenv("PPD")) : NULL;
  cups_option_t *opts = NULL;
  int nopts = cupsParseOptions(argv[5], 0, &opts);
  if (ppd) { ppdMarkDefaults(ppd); cupsMarkOptions(ppd, nopts, opts); }

  const char *paper = choice(ppd, "PaperType", "Normal");
  const char *speed = choice(ppd, "PrintSpeed", "Normal");
  const char *dark = choice(ppd, "Darkness", "8");
  int gap = atoi(choice(ppd, "GapsHeight", "3"));
  int dither = !strcmp(choice(ppd, "HalftoneType", "None"), "ErrorDiffusion");
  int rotate = !strcmp(choice(ppd, "Origin", "Default"), "Rotation180");

  cups_raster_t *ras = cupsRasterOpen(fd, CUPS_RASTER_READ);
  if (!ras) { fputs("ERROR: raster invalido\n", stderr); return 1; }
  cups_page_header2_t h;
  int pages = 0;
  while (!canceled && cupsRasterReadHeader2(ras, &h)) {
    unsigned w = h.cupsWidth, ht = h.cupsHeight, bw = (w + 7) / 8;
    if (h.cupsBitsPerPixel != 8 || h.cupsColorOrder != CUPS_ORDER_CHUNKED || !w || !ht || w > 4096 || ht > 40000 || h.cupsBytesPerLine < w) {
      fputs("ERROR: formato de pagina nao suportado\n", stderr); return 1;
    }
    int black_is_high = h.cupsColorSpace == CUPS_CSPACE_K;
    unsigned char *line = malloc(h.cupsBytesPerLine), *bits = malloc((size_t)bw * ht);
    int *err = calloc(w + 2, sizeof(int)), *nxt = calloc(w + 2, sizeof(int));
    if (!line || !bits || !err || !nxt) { fputs("ERROR: sem memoria\n", stderr); return 1; }
    memset(bits, 0xFF, (size_t)bw * ht);               // TSPL: bit 0 = preto
    for (unsigned y = 0; y < ht; y++) {
      if (cupsRasterReadPixels(ras, line, h.cupsBytesPerLine) != h.cupsBytesPerLine) { fputs("ERROR: pagina incompleta\n", stderr); return 1; }
      memset(nxt, 0, (w + 2) * sizeof(int));
      for (unsigned x = 0; x < w; x++) {
        int g = black_is_high ? 255 - line[x] : line[x]; // 0 = preto
        if (dither) g += err[x + 1] / 16;
        int out = g < 128 ? 0 : 255;
        if (!out) bits[(size_t)y * bw + x / 8] &= (unsigned char)~(0x80 >> (x & 7));
        if (dither) {
          int e = g - out;
          err[x + 2] += e * 7; nxt[x] += e * 3; nxt[x + 1] += e * 5; nxt[x + 2] += e;
        }
      }
      int *t = err; err = nxt; nxt = t;
    }
    if (canceled) break;                                // nada desta pagina foi enviado

    if (!pages) fputs("REM KPIM600\r\n", stdout);
    printf("SIZE %.1f mm,%.1f mm\r\n", w * 25.4 / h.HWResolution[0], ht * 25.4 / h.HWResolution[1]);
    if (!strcmp(paper, "LabelGaps")) printf("GAP %d mm,0 mm\r\n", gap);
    else if (!strcmp(paper, "LabelMark")) printf("BLINE %d mm,0 mm\r\n", gap);
    else if (!strcmp(paper, "Continue")) printf("GAP 0 mm,0 mm\r\n");
    printf("REFERENCE 0,0\r\nDIRECTION %d,0\r\n", rotate);
    if (strcmp(speed, "Normal")) printf("SPEED %d\r\n", atoi(speed));
    printf("DENSITY %d\r\nSET TEAR ON\r\nCLS\r\n", atoi(dark));
    // So envia faixas com conteudo: o Bluetooth e lento e o branco e desnecessario.
    for (unsigned y = 0; y < ht;) {
      if (blank(bits + (size_t)y * bw, bw)) { y++; continue; }
      unsigned end = y + 1, last = y + 1;
      while (end < ht && end - last < 8) { if (!blank(bits + (size_t)end * bw, bw)) last = end + 1; end++; }
      unsigned l = bw, r = 0;
      for (unsigned j = y; j < last; j++)
        for (unsigned i = 0; i < bw; i++)
          if (bits[(size_t)j * bw + i] != 0xFF) { if (i < l) l = i; if (i + 1 > r) r = i + 1; }
      printf("BITMAP %u,%u,%u,%u,0,", l * 8, y, r - l, last - y);
      for (unsigned j = y; j < last; j++) fwrite(bits + (size_t)j * bw + l, 1, r - l, stdout);
      fputs("\r\n", stdout);
      y = last;
    }
    printf("PRINT 1,%u\r\n", h.NumCopies ? h.NumCopies : 1);
    if (fflush(stdout)) { perror("ERROR: saida"); return 1; }
    fprintf(stderr, "PAGE: %d %u\n", ++pages, h.NumCopies ? h.NumCopies : 1);
    free(line); free(bits); free(err); free(nxt);
  }
  cupsRasterClose(ras);
  if (!pages && !canceled) { fputs("ERROR: nenhuma pagina\n", stderr); return 1; }
  return 0;
}
