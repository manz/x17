"""Five-hundred-and-thirty-third round: does a0200017 60300002 .. write A16?

Kit 532 / mk101: A16 is 0 after 20c00010 22d80000 and 2 at 43a00012 32080010.  a0200017 60300002 .. (a0200017 60300002 80202004, h[29:25]
= 16) runs just before 43a00012 32080010 and, in x17, writes s1 <- 2.  Kit 463's frames (A / B, p 0 / 1),
A16 <- 0x55, two nops, the word, two nops, 43e00019 08010000 .. as the A16 readout (s15 <- A16), kit 463's dump:
  046d_<f>_<p>.
Read 292 bytes.  Wipe first.

    python3 -I mk533.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk527  # noqa: E402

WA020001760300002 = [0xA0200017, 0x60300002, 0x80202004]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("046d_%s_%d" % (f, p), f == "B", p) for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, b, p) in enumerate(rows, 1):
            pre = K.asm("lda A16, #0x55") + [K.NOP] * 2
            K.write(out, name, mk463.kit(pre + WA020001760300002 + [K.NOP] * 2 + mk527.W43E0001908010000, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out533"))
