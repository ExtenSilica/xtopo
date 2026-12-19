/* Xtopo on one 64x46 frame: pixels, horizontal and vertical pairs and 2x2 squares above a
 * threshold, then chi and the perimeter.
 *
 * xs_ref: four pixels are compared at once (SWAR) and 32 of them become one mask M, whose
 * byte b, bit k is pixel 4k + b. The right neighbour of byte b is byte b + 1 of the same
 * mask, and byte 0 of the next pixel group for byte 3, so no bit has to be gathered in pixel
 * order. Carry-save adders count the bits of the masks, so only one word in eight gets a full
 * population count.
 * xs_acc: tp.cfg, tp.px8, tp.eol and tp.get.
 * The frame is 64 pixels wide, so the row is eight px8 groups or two masks. */
#include <stddef.h>
#include <stdint.h>
#include "neorv32/cfu.h"
#include "xs.h"

static void store6(uint8_t *out, uint32_t n, uint32_t eh, uint32_t ev, uint32_t f) {
  uint32_t *o = (uint32_t *)(void *)out;
  o[0] = n; o[1] = eh; o[2] = ev; o[3] = f;
  o[4] = n - eh - ev + f;
  o[5] = 4u * n - 2u * (eh + ev);
}

static inline uint32_t total(uint32_t v, uint32_t ones) {
  uint32_t r;
  __asm__("mul %0, %1, %2" : "=r"(r) : "r"(v), "r"(ones));
  return r >> 24;
}
static inline uint32_t pop(uint32_t x) {
  x = x - ((x >> 1) & 0x55555555u);
  x = (x & 0x33333333u) + ((x >> 2) & 0x33333333u);
  return total((x + (x >> 4)) & 0x0F0F0F0Fu, 0x01010101u);
}

#define FA(s, c, x, y, z) do { uint32_t a_ = (x), b_ = (y), c_ = (z), t_ = a_ ^ b_; \
  (s) = t_ ^ c_; (c) = (t_ & c_) | (a_ & b_); } while (0)

/* Set bits of w[0..n), or of w[i] & w[i + 2] (a row and the next one) when pairs is set. */
static inline __attribute__((always_inline)) uint32_t count(const uint32_t *w, unsigned n, int pairs) {
  uint32_t one = 0, two = 0, four = 0, sum = 0, c0, c1, d0, d1, e;
  const uint32_t *end = w + (n & ~7u);
#define W(i) (pairs ? w[i] & w[(i) + 2] : w[i])
  for (; w != end; w += 8) {
    FA(one, c0, one, W(0), W(1)); FA(one, c1, one, W(2), W(3)); FA(two, d0, two, c0, c1);
    FA(one, c0, one, W(4), W(5)); FA(one, c1, one, W(6), W(7)); FA(two, d1, two, c0, c1);
    FA(four, e, four, d0, d1);
    sum += pop(e);
  }
  sum = 8u * sum + 4u * pop(four) + 2u * pop(two) + pop(one);
  for (end = w + (n & 7u); w != end; w++) sum += pop(W(0));
  return sum;
}

/* 32 pixels: bit 7 of each byte is the comparison, shifted into place */
static inline __attribute__((always_inline)) uint32_t mask32(const uint32_t *p, uint32_t bias, int high) {
  const uint32_t low7 = 0x7F7F7F7Fu, top = 0x80808080u;
  uint32_t m = 0;
#define PX(k) do { uint32_t x = p[k], y = (x & low7) + bias; y = (high ? (y & x) : (y | x)) & top; m |= y >> (7 - (k)); } while (0)
  PX(0); PX(1); PX(2); PX(3); PX(4); PX(5); PX(6); PX(7);
  return m;
}

#define MAXROWS 46u   /* a 64-pixel frame in the mailbox */

static inline __attribute__((always_inline)) void masks(const uint32_t *p, uint32_t *w, uint32_t rows, uint32_t bias, int high) {
  for (uint32_t *end = w + 2u * rows; w != end; w += 2, p += 16) { w[0] = mask32(p, bias, high); w[1] = mask32(p + 8, bias, high); }
}

__attribute__((noinline))
void xs_ref(const uint8_t *in, size_t n_in, uint8_t *out) {
  (void)n_in;
  const uint16_t *head = (const uint16_t *)(const void *)in;
  uint32_t rows = head[1], thr = head[2], n, eh, ev, f, w[2u * MAXROWS];
  if (rows == 0 || rows > MAXROWS) return;
  const uint32_t *p = (const uint32_t *)(const void *)(in + 8);
  if (thr >= 128u) masks(p, w, rows, (0x100u - thr) * 0x01010101u, 1);
  else masks(p, w, rows, (0x80u - thr) * 0x01010101u, 0);
  n = count(w, 2u * rows, 0);
  ev = count(w, 2u * rows - 2u, 1);
  /* horizontal pairs, in place. Right of byte 3, bit k, is byte 0, bit k + 1; the last
   * pixel of the first mask has the second mask on its right */
  for (uint32_t *q = w, *end = w + 2u * rows; q != end; q += 2) {
    uint32_t a = q[0], b = q[1];
    q[0] = a & ((a >> 8) | ((a << 23) & 0x7F000000u) | (b << 31));
    q[1] = b & ((b >> 8) | ((b << 23) & 0x7F000000u));
  }
  eh = count(w, 2u * rows, 0);
  f = count(w, 2u * rows - 2u, 1);
  store6(out, n, eh, ev, f);
}

__attribute__((noinline))
void xs_acc(const uint8_t *in, size_t n_in, uint8_t *out) {
  (void)n_in;
  const uint16_t *head = (const uint16_t *)(const void *)in;
  const uint32_t *p = (const uint32_t *)(const void *)(in + 8), *end = p + 16u * head[1];
  tp_cfg(head[0], head[2]);
  for (; p != end; p += 16) {
    tp_px8(p[0], p[1]); tp_px8(p[2], p[3]); tp_px8(p[4], p[5]); tp_px8(p[6], p[7]);
    tp_px8(p[8], p[9]); tp_px8(p[10], p[11]); tp_px8(p[12], p[13]); tp_px8(p[14], p[15]);
    tp_eol();
  }
  store6(out, tp_get(0), tp_get(1), tp_get(2), tp_get(3));
}
