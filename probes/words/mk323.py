"""Three-hundred-and-twenty-third round: what 00c5d7f9 92142000 .. writes to p12.

On silicon each packet runs 41629506, 41629606, then reaches 4405d9c6 (after 41629606) and leaves to 44029ee6;
7041f78b (7041f78b, jmp to c405d7e6 on !p12) is the branch into c405d7e6 .. 4405d9c6 on that stretch.
x17 has p12 = 1 at 7041f78b, set by 0x230 00c5d7f9 92142000 61d60030 01b02801, run generically
as s6 <- 0, e1 <- 0x2EBF, p12 <- 1.
  p_P_S   p all P (0 or 1) and s6 = S (0x10 or 0) first, then 0x230.
Out: p12, s6, e1, p13 (slots 0 .. 3).  Read 16 bytes.

    python3 -I mk323.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W230 = [0x00C5D7F9, 0x92142000, 0x61D60030, 0x01B02801]


def kit(p, s6):
    w = K.seeds() + K.asm(*K.p_all(p)) + K.asm("ldi s6, #%#x" % s6) + [K.NOP]
    w += W230 + [K.NOP] * 3
    w += K.out_p(12, 0) + K.out_s(6, 1) + K.out_e(1, 2) + K.out_p(13, 3)
    return w + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for p in (0, 1):
            for s6 in (0x10, 0):
                i += 1
                name = "p_%d_%x" % (p, s6)
                K.write(out, name, kit(p, s6))
                f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out323"))
