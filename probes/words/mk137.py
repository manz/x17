"""Hundred-and-thirty-seventh round: 1020's word from the decoder's registers.

aba00017 0310a812 26000104 left s2 = 0 in kits (seeds; kit 136 with s3 0..0x323) and in 1020's
frame, but s2 = 0x20 in a longer program, where s10 = 0x388A and s13 = 8 (x17 had both 0; with
seeds they are 0xA23 / 0xD23).  Each file: s1..s15, e1..e15, R1..R15 set to the program's values
at that word (s1 5, s4 4, s5 0x68, s7 1, s8 1, s3 1; e3 0x31, e4 1, e5 0x480; R3 0x31, R5 0xC00,
R8 0x1451, R12 1; others 0) plus the variant; p as there (p3 p4 p6 p8 p9 p10 p12 p13 set); the
word; slot 0 = s2.  Read 4 bytes.
  dec          s10 0x388A, s13 8
  s13_1        s13 1
  s13_123      s13 0x123
  s10_0        s10 0
  s13_0        s13 0

    python3 -I mk137.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0xABA00017, 0x0310A812, 0x26000104]
S = {1: 5, 3: 1, 4: 4, 5: 0x68, 7: 1, 8: 1, 10: 0x388A, 13: 8}
E = {3: 0x31, 4: 1, 5: 0x480}
R = {3: 0x31, 5: 0xC00, 8: 0x1451, 12: 1}
P = (3, 4, 6, 8, 9, 10, 12, 13)
CASES = (("dec", {}), ("s13_1", {13: 1}), ("s13_123", {13: 0x123}), ("s10_0", {10: 0}), ("s13_0", {13: 0}))


def kit(var):
    s = dict(S)
    s.update(var)
    lines = ["lde e%d, #%#x" % (k, E.get(k, 0)) for k in range(1, 16)] + ["rimm R%d, #%#x" % (k, R.get(k, 0)) for k in range(1, 16)]
    lines += K.p_all(0) + ["x18.pset p%d" % k for k in P]
    w = K.seeds() + K.asm(*lines)
    for k in range(1, 16):
        w += K.asm(*K.load24(k, s.get(k, 0))) if k != 13 else []
    w += K.asm("ldi s13, #%#x" % s[13]) + [K.NOP, K.NOP] + WORD + [K.NOP, K.NOP, K.NOP]
    return w + K.out_s(2, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, var) in enumerate(CASES, 1):
            K.write(out, name, kit(var))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out137"))
