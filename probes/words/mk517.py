"""Five-hundred-and-seventeenth round: what 9c05d455 2be39990 stores.

ck119: silicon's Y:0x2E8C is 2 by 40000005's first arrival; x17's only writer is 9c05d455 2be39990
(9c05d455 2be39990, no form), which stores 0 there through e1 after 07c00012 24080000 .. 07c00012 26080008's tests set
p2 .. p5.  Kit 463's frames; e1 <- 0x700, the word, then e2 <- 0x700 and s9 <- Y:[e2] (dld) in
place of kit 476's copy:
  1c2c_<f>_<p>: p all 0 / 1;  1c2c_p<k>: A frame, p all 0 but p<k> (k = 2 .. 5).
Read 292 bytes.  Wipe first.

    python3 -I mk517.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402

W9C05D4552BE39990 = [0x9C05D455, 0x2BE39990]
CELL = 0x700


def body(pre):
    post = K.asm("lde e2, #%#x" % CELL, "dld s0, A0, s9, e2")
    return pre + K.asm("lde e1, #%#x" % CELL) + [K.NOP] + W9C05D4552BE39990 + [K.NOP] + post + [K.NOP]


def rows():
    for f in "AB":
        for p in (0, 1):
            yield "9c05d4552be39990_%s_%d" % (f, p), body([]), f == "B", p
    for k in range(2, 6):
        yield "9c05d4552be39990_p%d" % k, body(K.asm("x18.pset p%d" % k)), False, 0


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows(), 1):
            K.write(out, name, mk463.kit(w, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out517"))
