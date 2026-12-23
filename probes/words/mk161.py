"""Hundred-and-sixty-first round: does 1126's 00000016 54640000 4002e740 write p1 (1388)?

1126 measured it clearing e6 and R7 and nothing else.  In the program (00000016 54640000 .., e6 0x13CE before)
silicon has p1 = 1 after it where x17 keeps 0, and 804e3eac's pcond then branches away.
Each file: seeds, p1..p15 = P, e6 = E, R7 = R; the word; three nops; slots 0..1 = e6, R7, 2..17 =
p0..p15.  Read 72 bytes.
  p0_pos      P 0, E 0x13CE, R 0x3007 (the program's e6)
  p1_pos      P 1, E 0x13CE, R 0x3007
  p0_zero     P 0, E 0,      R 0x3007
  p0_neg      P 0, E 0x8000, R 0x3007
  p0_pos_r0   P 0, E 0x13CE, R 0

    python3 -I mk161.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0x00000016, 0x54640000, 0x4002E740]
CASES = (("p0_pos", 0, 0x13CE, 0x3007), ("p1_pos", 1, 0x13CE, 0x3007), ("p0_zero", 0, 0, 0x3007),
         ("p0_neg", 0, 0x8000, 0x3007), ("p0_pos_r0", 0, 0x13CE, 0))


def kit(p, e6, r7):
    w = K.seeds() + K.asm(*K.p_all(p), "lde e6, #%#x" % e6, "rimm R7, #%#x" % r7) + [K.NOP, K.NOP]
    w += WORD + [K.NOP, K.NOP, K.NOP]
    w += K.out_e(6, 0) + K.out_r(7, 1)
    for k in range(16):
        w += K.out_p(k, 2 + k)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, p, e6, r7) in enumerate(CASES, 1):
            K.write(out, name, kit(p, e6, r7))
            f.write("%d %s one 72\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out161"))
