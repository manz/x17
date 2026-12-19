"""Hundred-and-twentieth round: ytst 00000014 02211000 into p2.

ytst (fact 99): p<S[14:11]> <- (Y:[e<S[24:21]>] & 1) == 0.  In a longer program
00000014 02211000 (e1, p2) read Y:[e1] = 0 and left p2 = 0 where the rule gives 1.
e1 = 0x40, Y:[0x40] = V, p all preset to P before the word; slots 0 / 1 = p2, p3.  Read 8 bytes.
  p2_vV_pP   the word as found, V in 0, 1, 2, 0x10, 0x11; P = 1 (and P = 0 for V = 0, 1)
  p3_v0_p1   S = 02211800 (p3), V = 0, P = 1

    python3 -I mk120.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

HEAD = 0x00000014
CASES = [("p2_v%x_p1" % v, 0x02211000, v, 1) for v in (0, 1, 2, 0x10, 0x11)]
CASES += [("p2_v%x_p0" % v, 0x02211000, v, 0) for v in (0, 1)] + [("p3_v0_p1", 0x02211800, 0, 1)]


def copy_p(k):
    return [0x9D82942E, 0x00240006 | k << 24, K.NOP]


def kit(s, v, p):
    w = K.seeds() + K.asm("ldi s9, #%#x" % v) + K.store(9, 0x40) + [K.NOP]
    w += K.asm(*K.p_all(p), "lde e1, #0x40") + [K.NOP, K.NOP]
    w += [HEAD, s, K.NOP, K.NOP, K.NOP]
    return w + copy_p(2) + K.out_s(12, 0) + copy_p(3) + K.out_s(12, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, s, v, p) in enumerate(CASES, 1):
            K.write(out, name, kit(s, v, p))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out120"))
