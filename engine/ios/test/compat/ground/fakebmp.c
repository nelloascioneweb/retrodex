/* Pictures in memory for rgss.rb: gcc -O2 -shared -fPIC -o fakebmp.so fakebmp.c */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
typedef struct { int w, h; uint32_t *p; } B;
B *bnew(int w, int h) { B *b = malloc(sizeof *b); b->w = w; b->h = h; b->p = calloc((size_t)w * h, 4); return b; }
void bfree(B *b) { free(b->p); free(b); }
void bclear(B *b) { memset(b->p, 0, (size_t)b->w * b->h * 4); }
void bput(B *b, const char *s) { memcpy(b->p, s, (size_t)b->w * b->h * 4); }
void bget(B *b, char *s) { memcpy(s, b->p, (size_t)b->w * b->h * 4); }
uint32_t bpx(B *b, int x, int y) { return x < 0 || y < 0 || x >= b->w || y >= b->h ? 0 : b->p[(long)y * b->w + x]; }
static uint32_t over(uint32_t d, uint32_t s) {
	int sa = s >> 24, da = d >> 24, oa;
	uint32_t r = 0;
	if (!sa) return d;
	if (sa == 255 || !da) return s;
	oa = sa * 255 + da * (255 - sa);
	for (int k = 0; k < 24; k += 8)
		r |= (uint32_t)((((s >> k) & 255) * sa * 255 + ((d >> k) & 255) * da * (255 - sa) + oa / 2) / oa) << k;
	return r | (uint32_t)((oa + 127) / 255) << 24;
}
void bblt(B *d, int x, int y, B *s, int sx, int sy, int w, int h) {
	if (sx < 0) { x -= sx; w += sx; sx = 0; }
	if (sy < 0) { y -= sy; h += sy; sy = 0; }
	if (x < 0) { sx -= x; w += x; x = 0; }
	if (y < 0) { sy -= y; h += y; y = 0; }
	if (sx + w > s->w) w = s->w - sx;
	if (sy + h > s->h) h = s->h - sy;
	if (x + w > d->w) w = d->w - x;
	if (y + h > d->h) h = d->h - y;
	for (int j = 0; j < h; j++) {
		uint32_t *a = d->p + (long)(y + j) * d->w + x, *b = s->p + (long)(sy + j) * s->w + sx;
		for (int i = 0; i < w; i++) a[i] = over(a[i], b[i]);
	}
}
void bfill(B *b, int x, int y, int w, int h, uint32_t v) {
	for (int j = y < 0 ? 0 : y; j < y + h && j < b->h; j++)
		for (int i = x < 0 ? 0 : x; i < x + w && i < b->w; i++) b->p[(long)j * b->w + i] = v;
}
