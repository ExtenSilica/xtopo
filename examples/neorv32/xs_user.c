/* Harness kernels for one frame that fits in the mailbox.
 * xs_ref is the fused software: SWAR compare, mul join, one pass.
 * xs_acc is tp.cfg, tp.px8, tp.eol and tp.get of n, e_h, e_v and f.
 * Chi and the perimeter are computed in store6. tp.bits is future work.
 * The 64x46 frame is a multiple of 64, so the row is eight px8 groups. */
#include <stddef.h>
#include <stdint.h>
#include "neorv32/cfu.h"
#include "xs.h"

static void load_frame(const uint8_t *in, uint32_t *w, uint32_t *h, uint32_t *t,
                       const uint8_t **px) {
  *w = (uint32_t)in[0] | ((uint32_t)in[1] << 8);
  *h = (uint32_t)in[2] | ((uint32_t)in[3] << 8);
  *t = (uint32_t)in[4] | ((uint32_t)in[5] << 8);
  *px = in + 8;
}

static void store6(uint8_t *out, uint32_t n, uint32_t eh, uint32_t ev, uint32_t f) {
  int32_t chi = (int32_t)n - (int32_t)eh - (int32_t)ev + (int32_t)f;
  uint32_t per = 4u * n - 2u * (eh + ev);
  uint32_t vals[6] = {n, eh, ev, f, (uint32_t)chi, per};
  for (int i = 0; i < 6; i++) {
    out[i * 4 + 0] = (uint8_t)vals[i];
    out[i * 4 + 1] = (uint8_t)(vals[i] >> 8);
    out[i * 4 + 2] = (uint8_t)(vals[i] >> 16);
    out[i * 4 + 3] = (uint8_t)(vals[i] >> 24);
  }
}

static inline uint32_t pop(uint32_t x) {
  x = x - ((x >> 1) & 0x55555555u);
  x = (x & 0x33333333u) + ((x >> 2) & 0x33333333u);
  x = (x + (x >> 4)) & 0x0F0F0F0Fu;
  return (x * 0x01010101u) >> 24;
}

static inline uint32_t join4(uint32_t r) {
  uint32_t p;
  uint32_t a = r >> 7;
  uint32_t b = 0x08040201u;
  asm volatile("mul %0, %1, %2" : "=r"(p) : "r"(a), "r"(b));
  return p >> 24;
}

static inline uint32_t mask_hi(uint32_t x, uint32_t bias) {
  return ((x & 0x7F7F7F7Fu) + bias) & x & 0x80808080u;
}

static inline uint32_t mask_lo(uint32_t x, uint32_t bias) {
  return (((x & 0x7F7F7F7Fu) + bias) | x) & 0x80808080u;
}

static inline uint32_t pack32_hi(const uint32_t *px, uint32_t bias) {
  uint32_t acc = 0;
  for (int i = 0; i < 8; i++) {
    acc = (acc << 4) | (join4(mask_hi(px[i], bias)) & 0xFu);
  }
  return acc;
}

static inline uint32_t pack32_lo(const uint32_t *px, uint32_t bias) {
  uint32_t acc = 0;
  for (int i = 0; i < 8; i++) {
    acc = (acc << 4) | (join4(mask_lo(px[i], bias)) & 0xFu);
  }
  return acc;
}

static inline void accum(uint32_t a, uint32_t b, uint32_t *ha, uint32_t *hc,
                         uint32_t *n, uint32_t *eh, uint32_t *ev, uint32_t *f) {
  uint32_t c = a & b;
  *n += pop(a);
  *eh += pop(a & ((a >> 1) | (*ha << 31)));
  *ev += pop(c);
  *f += pop(c & ((c >> 1) | (*hc << 31)));
  *ha = a & 1u;
  *hc = c & 1u;
}

__attribute__((noinline))
void xs_ref(const uint8_t *in, size_t n_in, uint8_t *out) {
  (void)n_in;
  uint32_t width, height, thr;
  const uint8_t *px;
  load_frame(in, &width, &height, &thr, &px);
  (void)width;
  const uint32_t *src = (const uint32_t *)(uintptr_t)px;
  uint32_t n = 0, eh = 0, ev = 0, f = 0;
  uint32_t prev0 = 0, prev1 = 0;
  if (thr >= 128u) {
    uint32_t bias = (0x80u - (thr - 128u)) * 0x01010101u;
    for (uint32_t y = 0; y < height; y++) {
      const uint32_t *row = src + y * 16u;
      uint32_t a0 = pack32_hi(row, bias);
      uint32_t a1 = pack32_hi(row + 8, bias);
      uint32_t ha = 0, hc = 0;
      accum(a0, prev0, &ha, &hc, &n, &eh, &ev, &f);
      accum(a1, prev1, &ha, &hc, &n, &eh, &ev, &f);
      prev0 = a0;
      prev1 = a1;
    }
  } else {
    uint32_t bias = (0x80u - thr) * 0x01010101u;
    for (uint32_t y = 0; y < height; y++) {
      const uint32_t *row = src + y * 16u;
      uint32_t a0 = pack32_lo(row, bias);
      uint32_t a1 = pack32_lo(row + 8, bias);
      uint32_t ha = 0, hc = 0;
      accum(a0, prev0, &ha, &hc, &n, &eh, &ev, &f);
      accum(a1, prev1, &ha, &hc, &n, &eh, &ev, &f);
      prev0 = a0;
      prev1 = a1;
    }
  }
  store6(out, n, eh, ev, f);
}

__attribute__((noinline))
void xs_acc(const uint8_t *in, size_t n_in, uint8_t *out) {
  (void)n_in;
  uint32_t width, height, thr;
  const uint8_t *px;
  load_frame(in, &width, &height, &thr, &px);
  tp_cfg(width, thr);
  const uint32_t *src = (const uint32_t *)(uintptr_t)px;
  uint32_t groups = width / 8u;
  for (uint32_t y = 0; y < height; y++) {
    const uint32_t *row = src + y * groups * 2u;
    for (uint32_t g = 0; g < groups; g++) {
      tp_px8(row[g * 2u], row[g * 2u + 1u]);
    }
    tp_eol();
  }
  store6(out, tp_get(0), tp_get(1), tp_get(2), tp_get(3));
}
