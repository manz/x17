"""Four-hundred-and-fifteenth round: what sets 00000003 00000000 ..'s p7.

1485 measured 00000003 00000000 0798e000 1860000c 0002c000 00200120 setting p7 from p
clear on two seed sets.  On the route silicon has p7 = 1 after its first pass and 0 after its
second: the same Y load (0x880) both times, A12 = R12 = 0 before the first and 1 before the second.
Its X read goes through A12 (w3[4:0]).  census.py's _a frame, gen.py seeds, p all 0, then:
  x_A_V_R   A12 <- A, X:[A] <- V, R12 <- R   (A 0x0C00 / 0 / 1, V 0 / 1 / 0x880, R 0 / 1)
Read 292 bytes.  Wipe first.

    python3 -I mk415.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W00000003000000000798E000 = [0x00000003, 0x00000000, 0x0798E000, 0x1860000C, 0x0002C000, 0x00200120]


def kit(a, v, r):
    pre = K.asm("lda A1, #%#x" % a, "ldi s2, #%#x" % v) + [K.NOP] + K.asm("stx A1, s2") + [K.NOP]
    setup = K.asm("lda A12, #%#x" % a, "rimm R12, #%#x" % r, *K.p_all(0))
    body, _ = C.dump_a()
    return pre + C.seeds(False) + setup + [K.NOP] + W00000003000000000798E000 + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("x_%x_%x_%x" % (a, v, r), kit(a, v, r)) for a in (0xC00, 0, 1) for v in (0, 1, 0x880) for r in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out415"))
