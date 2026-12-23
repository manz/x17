"""Three-hundred-and-twenty-fifth round: 2fa00012 2c080000 and 19ca31cb on A11 and p14.

Silicon, packet 0, at 2fa00012 2c080000's second arrival: p6 1, p14 0, p10 1, A11 2, A15 7, as x17.  x17 runs
2fa00012 2c080000 2fa00012 2c080000 as p6 <- A11 <= 0 (tst cond 29) and 19ca31cb as p6 <- p14 | p6,
so 5860fbab (jmp on p6) falls through there.
  t_A_K     A11 = A, p14 = K, p6 1, then 2fa00012 2c080000 alone.
  tp_A_K    the same, then 2fa00012 2c080000 and 19ca31cb.
Out p6, p14 (slots 0, 1).  Read 8 bytes.

    python3 -I mk325.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W2FA000122C080000 = [0x2FA00012, 0x2C080000]
W19CA31CB = [0x19CA31CB]
A11S = (0, 1, 2, 3, 0xFFFF)


def kit(a11, p14, plog):
    w = K.seeds() + K.asm(*K.p_all(1)) + K.asm("lda A11, #%#x" % a11) + [K.NOP]
    if not p14:
        w += K.asm("x18.pclr p14")
    w += [K.NOP] + W2FA000122C080000 + (W19CA31CB if plog else []) + [K.NOP] * 3
    return w + K.out_p(6, 0) + K.out_p(14, 1) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for plog in (False, True):
            for a11 in A11S:
                for p14 in (0, 1):
                    i += 1
                    name = "%s_%x_%d" % ("tp" if plog else "t", a11, p14)
                    K.write(out, name, kit(a11, p14, plog))
                    f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out325"))
