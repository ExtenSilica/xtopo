/* Xtopo custom-0. funct7 is 0. rd of cfg, px8 and eol is x0.
 * funct3 010 (tp.bits, 64 binary pixels) is future work: this version
 * does not implement it and that encoding does not complete.
 * tp.get returns n, e_h, e_v and f. Chi and the perimeter are software. */
#ifndef XTOPO_CFU_H
#define XTOPO_CFU_H
#include <stdint.h>

static inline void tp_cfg(uint32_t width, uint32_t threshold) {
  asm volatile(".insn r 0x0B, 0, 0, x0, %0, %1" :: "r"(width), "r"(threshold));
}

static inline void tp_px8(uint32_t lo, uint32_t hi) {
  asm volatile(".insn r 0x0B, 1, 0, x0, %0, %1" :: "r"(lo), "r"(hi));
}

static inline void tp_eol(void) {
  asm volatile(".insn r 0x0B, 3, 0, x0, x0, x0");
}

static inline uint32_t tp_get(uint32_t sel) {
  uint32_t r;
  asm volatile(".insn r 0x0B, 4, 0, %0, %1, x0" : "=r"(r) : "r"(sel));
  return r;
}
#endif
