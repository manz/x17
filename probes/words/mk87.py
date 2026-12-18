"""Eighty-seventh round: how many delay slots does an AAC jump-and-load word run?

10a28819 48ec0513 00000000 e0000001 (0x6BB: jumps q + 0x123B, e6 <- R2 + 0x1451).  x17 runs two
delay bundles after it (fact 94's rule); in the decoder silicon does not run 0x6C0 there, so the
count is 0 or 1.  The word at kit q J, then three x18.pset bundles (p3, p4, p5), then nops to
J + 0x123B, where slots 0 / 1 / 2 = p3, p4, p5, then halt.  p all 0 first.  A slot that ran shows
1.  12 bytes.

    python3 -I mk87.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001]


def kit():
    w = K.seeds() + K.asm(*K.p_all(0)) + [K.NOP, K.NOP]
    j = len(w)
    w += W + K.asm("x18.pset p3") + K.asm("x18.pset p4") + K.asm("x18.pset p5")
    w += [K.NOP] * (j + 0x123B - len(w))
    return w + K.out_p(3, 0) + K.out_p(4, 1) + K.out_p(5, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    K.write(out, "j6bb", kit())
    with open(os.path.join(out, "INDEX"), "w") as f:
        f.write("1 j6bb one 12\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out87"))
