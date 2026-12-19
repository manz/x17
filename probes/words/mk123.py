"""Hundred-and-twenty-third round: the x04 jump with its two delay slots and its landing.

Kit 122: 30a72404 00a0051a 10000000 08300000 80000838 3300001d alone gives e4 <- R6 + #h[26:11],
s7 <- Y:[e1], e1 kept; no s6 / e5 / A12.  In a longer program those came out s6 0x68 (Y:[0x1A19]),
e5 = A12 = 0x480 (Y:[0x14E4]) by the landing's next bundle.  Here the jump (to q + 0x28) with its
slots b0a689d6 00a04500 60002180 (q + 6) and 8050302b (q + 9), nops, then 80362a8b at the landing.
Y cells as kit 122 (0x14E4 = 0x4801, 0x1A19 = 0x6868, 0x10B1 = 0x1111 ...); e1 0x10B1, e4 0x2EC1,
e8 0x2EC4, A12 0x14AE, R6 0, s6 = 0.  After the landing word: slots 0..7 = s6, e1, e4, e5, e8,
A12, p3, R6 (R6 read before A12 this time).  Read 32 bytes.
  full      all four
  no_land   the landing word replaced by a nop
  no_slots  both delay slots nops, the landing word kept

    python3 -I mk123.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk122", os.path.join(HERE, "mk122.py"))
M122 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M122)
WORD, YCELLS, copy_e = M122.WORD, M122.YCELLS, M122.copy_e
SLOT1, SLOT2, LAND = [0xB0A689D6, 0x00A04500, 0x60002180], [0x8050302B], [0x80362A8B]


def copy_p(k):
    return [0x9D82942E, 0x00240006 | k << 24, K.NOP]


def kit(slots, land):
    w = K.seeds() + K.asm(*K.p_all(0))
    for a, v in YCELLS.items():
        w += K.asm("ldi s9, #%#x" % v) + K.store(9, a) + [K.NOP]
    w += K.asm("lde e1, #0x10b1", "lde e4, #0x2ec1", "lde e5, #0", "lde e8, #0x2ec4", "lda A12, #0x14ae",
               "ldi s6, #0", "rimm R6, #0") + [K.NOP, K.NOP]
    q0 = len(w)
    w += WORD + (SLOT1 + SLOT2 if slots else [K.NOP] * 4)
    w += [K.NOP] * (q0 + 0x28 - len(w)) + (LAND if land else [K.NOP]) + [K.NOP, K.NOP]
    w += K.out_r(6, 7) + copy_e(1, 12) + K.out_s(12, 1) + copy_e(4, 12) + K.out_s(12, 2)
    w += copy_e(5, 12) + K.out_s(12, 3) + copy_e(8, 12) + K.out_s(12, 4) + copy_p(3) + K.out_s(12, 6)
    return w + K.out_s(6, 0) + K.out_a(12, 5)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, slots, land) in enumerate((("full", True, True), ("no_land", True, False), ("no_slots", False, True)), 1):
            K.write(out, name, kit(slots, land))
            f.write("%d %s one 32\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out123"))
