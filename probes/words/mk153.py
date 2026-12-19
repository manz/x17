"""Hundred-and-fifty-third round: c0400668's branch and what runs after it.

Kit 151: 00000019 .. (q), 00000018 88c00050 800380d9 06000000 (q + 4: Y:[e3] <- s1, e3 += 1,
e6 -= 1), 00000019 fff00129 .. (q + 8: s1 <- Y:[e2], e2 += 1), c0400668 (q + 0xC) repeat the
q + 4 .. q + 0xC body e6 times (2 -> 2 stores, e6 ending 0).  A longer program ended its loop with
e6 = 0xFFFF.  Here the same, then 8 one-syllable `alu s4, s4, s5, #14` (s5 = 1, s4 = 0): s4 counts
the bundles after c0400668 that ran (per pass, if they are delay slots inside the loop).  Slots
0..3 = e3, e6, s4, e2.  Read 16 bytes.  Y:[0x300..] = 1, e2 0x300, e3 0x400.
  n0, n1, n3     e6 = 0 / 1 / 3

    python3 -I mk153.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk151", os.path.join(HERE, "mk151.py"))
M151 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M151)


def kit(n):
    w = K.seeds() + K.asm(*K.p_all(0), "ldi s9, #1")
    for k in range(16):
        w += K.store(9, 0x300 + k) + [K.NOP]
    w += K.asm("lde e2, #0x300", "lde e3, #0x400", "lde e6, #%d" % n, "ldi s1, #0", "ldi s4, #0", "ldi s5, #1") + [K.NOP, K.NOP]
    w += M151.BODY + K.asm(*["alu s4, s4, s5, #14"] * 8) + [K.NOP] * 4
    c = M151.copy_e
    return w + c(3, 12) + K.out_s(12, 0) + c(6, 12) + K.out_s(12, 1) + c(2, 12) + K.out_s(12, 3) + K.out_s(4, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, n in enumerate((0, 1, 3), 1):
            K.write(out, "n%d" % n, kit(n))
            f.write("%d n%d one 16\n" % (i, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out153"))
