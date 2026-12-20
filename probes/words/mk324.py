"""Three-hundred-and-twenty-fourth round: AAC 0x13AD's p write.

Silicon, packet 0, first arrivals: p8 / p10 / p12 = 1 / 1 / 1 at 0x7DC, 1 / 0 / 1 at 0x13B4, and
0x13AA unreached, so 0x13AD (2989d1cb) is entered by a jump (x17: 0x1393's br on p6) and 0x13AE
(687e0e4b, jmp on p10 to 0x420 in x17) falls through.  x17 runs 0x13AD generically (no p moves)
and takes 0x13AE with p10 = 1.
  p_A_B   p10 = A, p12 = B, every other p 1, then 0x13AD.
Out p10, p12, p8, p6, p14 (slots 0 .. 4).  Read 20 bytes.

    python3 -I mk324.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W13AD = 0x2989D1CB


def kit(p10, p12):
    w = K.seeds() + K.asm(*K.p_all(1))
    clear = [k for k, v in ((10, p10), (12, p12)) if not v]
    if clear:
        w += K.asm(*("x18.pclr p%d" % k for k in clear))
    w += [K.NOP, W13AD] + [K.NOP] * 3
    w += K.out_p(10, 0) + K.out_p(12, 1) + K.out_p(8, 2) + K.out_p(6, 3) + K.out_p(14, 4)
    return w + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for a in (0, 1):
            for b in (0, 1):
                i += 1
                name = "p_%d_%d" % (a, b)
                K.write(out, name, kit(a, b))
                f.write("%d %s one 20\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out324"))
