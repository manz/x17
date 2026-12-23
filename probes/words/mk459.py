"""Four-hundred-and-fifty-ninth round: is 06600019 08088d00 ..'s s3 an X load at A3?

Kit 458: 06600019 08088d00 .. writes R1 <- R2 + 5, A3 <- A3 - 1 and s3 <- 0x000364 (A seeds, A3 = 0x230) /
0xFFCD24 (B seeds, A3 = 0x118), no fit over the seed registers; 24 bits, so perhaps X:[A3].
Each file plants X cells with stx (A20, s9) before kit 458's A frame (p all 0):
  plant    X:[0x22F] = 0x0ABCDE, X:[0x230] = 0x123456, X:[0x231] = 0x0FEDCB
  moved    the same plants, X:[0x300] = 0x0A5A5A, and A3 = 0x300 after the seeds
  none     no plants (kit 458's 1c84_A_0 again)
Read 292 bytes.  Wipe first.

    python3 -I mk459.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import census as C  # noqa: E402
import mk458  # noqa: E402

PLANTS = [(0x22F, 0x0ABCDE), (0x230, 0x123456), (0x231, 0x0FEDCB)]


def plant(cells):
    w = []
    for a, v in cells:
        w += K.asm("lda A20, #%#x" % a, *K.load24(9, v), "stx A20, s9") + [K.NOP]
    return w


def kit(cells, a3=None):
    w = plant(cells) + C.seeds(False)
    if a3 is not None:
        w += K.asm("lda A3, #%#x" % a3)
    w += K.asm(*K.p_all(0)) + [K.NOP] + mk458.C84 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("plant", kit(PLANTS)), ("moved", kit(PLANTS + [(0x300, 0x0A5A5A)], a3=0x300)), ("none", kit([]))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out459"))
