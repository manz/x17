"""Hundred-and-fifty-eighth round: which x18 writes e1 = 0x2ECE and which clears p2 (1383).

The AAC program's x18s at 0x18F9 / 0x18FD / 0x1901 (mk86's A / B / C, 00000018 c9800020 .. 0c000101,
word 3 A 004180ee, B 002180ee, C 000180ee): after A + B silicon has e1 = 0x2ECE where x17 has 0, and
after C p2 = 0 where x17 has 1.  Each file: seeds (e1 = 0x1010, e_k = 0x1000 + 0x10k), e11 = 3
(1320's repeat count, kept small), p1..p15 = P; the words, three nops; then slots
  0          e1 (through s9: s9 itself is not read)
  1..12      s1..s8, s10, s11, s12, s15
  13..22     e2..e11
  23..38     p0..p15
  39..53     R1..R15
Read 216 bytes (54 slots).
  a, b, ab, c, abc     p all 1
  c_p0, abc_p0         p all 0

    python3 -I mk158.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402


def x18(w3):
    return [0x00000018, 0xC9800020, w3, 0x0C000101]


XA, XB, XC = x18(0x004180EE), x18(0x002180EE), x18(0x000180EE)
S_READ = (1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 12, 15)
CASES = (("a", XA, 1), ("b", XB, 1), ("ab", XA + XB, 1), ("c", XC, 1), ("abc", XA + XB + XC, 1),
         ("c_p0", XC, 0), ("abc_p0", XA + XB + XC, 0))
SLOTS = 1 + len(S_READ) + 10 + 16 + 15


def copy_e(k, d):
    """s_d <- e_k (mk99's)."""
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def readout():
    # e1 first: every out_s reloads e1.  s before e / p / R, whose copies use s9 / s12 / s10.
    w = copy_e(1, 9) + K.out_s(9, 0)
    slot = 1
    for k in S_READ:
        w += K.out_s(k, slot)
        slot += 1
    for k in range(2, 12):
        w += K.out_e(k, slot)
        slot += 1
    for k in range(16):
        w += K.out_p(k, slot)
        slot += 1
    for k in range(1, 16):
        w += K.out_r(k, slot)
        slot += 1
    assert slot == SLOTS
    return w


def kit(body, p):
    w = K.seeds() + K.asm(*K.p_all(p), "lde e11, #3") + [K.NOP, K.NOP]
    return w + body + [K.NOP, K.NOP, K.NOP] + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, body, p) in enumerate(CASES, 1):
            K.write(out, name, kit(body, p))
            f.write("%d %s one %d\n" % (i, name, 4 * SLOTS))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out158"))
