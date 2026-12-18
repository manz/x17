"""Eighty-first round: which p does mk80's word negate into p1?

003801d6 18a82040 a042a100 (mk80: p1 <- 0 from p all 1, 1 from p all 0, nothing else).  Each file
sets p all 1, then clears p<k> (k = 1..15), runs the word, and stores p1 / p<k> in slots 0 / 1
(8 bytes).  p1 = 1 only in file k names the source.

    python3 -I mk81.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0x003801D6, 0x18A82040, 0xA042A100]


def kit(k):
    w = K.seeds() + K.asm(*K.p_all(1)) + K.asm("x18.pclr p%d" % k) + [K.NOP, K.NOP] + W + [K.NOP, K.NOP, K.NOP]
    return w + K.out_p(1, 0) + K.out_p(k, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for k in range(1, 16):
            K.write(out, "wa_clr_p%d" % k, kit(k))
            f.write("%d wa_clr_p%d one 8\n" % (k, k))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out81"))
