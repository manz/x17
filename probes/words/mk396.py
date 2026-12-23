"""Three-hundred-and-ninety-sixth round: 00000000 24840060 ..'s e12 source.

Kit 395: 00000000 24840060 .. alone (p5 clear, no jump) writes A5 <- R7 and e12 <- A 0 / B 0xF609 from
gen.py / shifted seeds; on the route e12 4 -> 8 with R7 4.  Its D is a fresh Y:[e<w4[8:5]>] =
Y:[e10] (w5[4] = 1), stale in those kits.  Here Y:[0x100k] <- Y_k for k = 0 .. 15 before the
seeds, then e_k <- 0x100k (k = 1 .. 15) and R7 <- R.  census.py's _a frame, p all 0.
  yP_R      Y pattern P (1: Y_k = 0x50 + k; 2: Y_k = 0x500 + 0x10k), R7 = R (4, 0x10).
Read 292 bytes.  Wipe first.

    python3 -I mk396.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W0000000024840060 = [0x00000000, 0x24840060, 0xB0000000, 0x00500003, 0x57100140, 0x00000010, 0x00000000]


def yval(p, k):
    return 0x50 + k if p == 1 else 0x500 + 0x10 * k


def kit(p, r7):
    pre = []
    for k in range(16):
        pre += K.asm("ldi s2, #%d" % yval(p, k)) + [K.NOP] + K.store(2, 0x100 * k) + [K.NOP]
    setup = ["lde e%d, #%#x" % (k, 0x100 * k) for k in range(1, 16)] + ["rimm R7, #%#x" % r7]
    w = pre + C.seeds(False) + K.asm(*setup, *K.p_all(0)) + [K.NOP] + W0000000024840060 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for p in (1, 2):
            for r7 in (4, 0x10):
                i += 1
                name = "y%d_%x" % (p, r7)
                K.write(out, name, kit(p, r7))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out396"))
