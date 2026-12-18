"""Hundred-and-fifth round: what do the three bundles after 1336's word do in a decoder's state?

A longer program, all registers equal at 1336's word, then by the bundle 0x0E syllables on:
s5 += 0x6015 (s9's value), s9 <- 0x5000 (X:[0x19C2]'s), and the counted jump (1337) ran down
from e1 0x80 to -1, so p10 was 1 entering it (0 before the word).  Halts can't land in between.
Here that state: s5 0x263DD, s9 0x6015, A11 0x19EE, e1 0x80, p all 0, X:[0x19EE..0x19F1] = 6015
2603F 76044 1D048, X:[0x19C2] = 0x5000; then the words as they stand at that point:
  [9c034359 00080595 52000110 0000002c]  1336's word (stalls at its q + 0x1C)
  d72278f0 61648002                      (x17: s9 <- X:[A11], A11 <- 0x13C7)
  c0000003 c0000002 b0174000 8080000b 00004000 001e8000   1337's counted jump
  nop, nop
then the readout, inside 1336's body where the word is present (14 syllables before the stall).
  w_a     with 1336's word; slots 0 / 1 = s5[15:0], s9[15:0] (one halfword each, Y:0x700 / 0x701)
  w_b     with 1336's word; slots 0 / 1 = e1, p10 (one halfword each)
  n_full  without it; out_s slots 0..4 = s5, s9, e1, p10, A11 (20 bytes)
Read 20 bytes from Y:0x700 for each (w_* use the first 4).

    python3 -I mk105.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W336 = [0x9C034359, 0x00080595, 0x52000110, 0x0000002C]
REST = [0xD72278F0, 0x61648002, 0xC0000003, 0xC0000002, 0xB0174000, 0x8080000B, 0x00004000, 0x001E8000, K.NOP, K.NOP]
XCELLS = {0x19EE: 0x6015, 0x19EF: 0x2603F, 0x19F0: 0x76044, 0x19F1: 0x1D048, 0x19C2: 0x5000}


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def copy_p(k):
    """s12 <- p_k (out_p's copy; writes A13)."""
    return [0x9D82942E, 0x00240006 | k << 24, K.NOP]


def state():
    w = K.seeds() + K.asm(*K.p_all(0))
    for a, v in XCELLS.items():
        w += K.asm("lda A20, #%#x" % a, *K.load24(9, v), "stx A20, s9") + [K.NOP]
    w += K.asm(*K.load24(5, 0x263DD), *K.load24(9, 0x6015), "lda A11, #0x19ee", "lde e1, #0x80")
    return w + [K.NOP, K.NOP]


def kit(name):
    if name == "n_full":
        return state() + REST + [K.NOP] + copy_e(1, 12) + K.out_s(12, 2) + copy_p(10) + K.out_s(12, 3) + \
            K.out_s(5, 0) + K.out_s(9, 1) + K.out_a(11, 4)
    if name == "w_a":
        tail = K.store(5, K.YOUT) + K.store(9, K.YOUT + 1)
    else:
        tail = copy_e(1, 12) + K.store(12, K.YOUT) + copy_p(10) + K.store(12, K.YOUT + 1)
    assert len(W336 + REST + tail) <= 0x1C, len(W336 + REST + tail)
    return state() + W336 + REST + tail + [K.NOP] * 8 + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, name in enumerate(("w_a", "w_b", "n_full"), 1):
            K.write(out, name, kit(name))
            f.write("%d %s one 20\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out105"))
