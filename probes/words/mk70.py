"""Seventieth round: an x16alu post-op cell an MP3 decoder runs at q 0x2F8.

1c600d56 00785230 e41a2f00: code 14, S1 op 0 (S1[15] = 0), n = 0, s2 <- s2 op s3, beside an X load
through A15 into s3.  x17 has code 14 measured at op 4 (a + b) only.  mk11's regs files (seeds
0 / 1, p all 0), and seeds 0 with s2 = -5 (ldi, 24-bit sign-extended), 312 bytes each.

    python3 -I mk70.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk11", os.path.join(HERE, "mk11.py"))
M11 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M11)
SW, FL = M11.SW, M11.FL

W2F8 = [0x1C600D56, 0x00785230, 0xE41A2F00]


def neg(index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0)) + M11.prep(0)
    w += K.asm("ldi s2, #0xfffb") + K.asm(*K.p_all(0)) + [K.NOP, K.NOP]
    return w + W2F8 + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for j in (0, 1):
            K.write(out, "w2f8_s%d" % j, M11.regs(W2F8, j, 0, j + 1))
            f.write("%d w2f8_s%d one 312\n" % (j + 1, j))
        K.write(out, "w2f8_neg", neg(3))
        f.write("3 w2f8_neg one 312\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out70"))
