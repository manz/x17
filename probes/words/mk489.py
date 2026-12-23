"""Four-hundred-and-eighty-ninth round: 0c000017 4002a002 .., 22000019 00064214 ..'s p1 test, and what kit 488's chain jumped on.

x17 stops at 0c000017 4002a002 .. (0c000017 4002a002 c0504800, no known form).  Kit 488's chain
(40229086..0x1AC5) never reached its dump, though each word alone did; 22000019 00064214 .. sets p1 there.
Kit 463's A / B frames, then kit 476's s9 <- e1 copy:
  1acb_<f>_<p>: 0c000017 4002a002 .. alone, p all p (0 / 1).
  bb_<v>:      Y:[0x1700] <- v, e2 <- 0x1700, then 22000019 00064214 .. (A frame, p all 0): its p1 for v = 0,
               1, 0x8000, 0xFFFF.
  ac0_1 / ab5_1: 88a73804 00c80508 .. / 0884c804 20000501 .. alone with p all 1 (A frame).
  nobb:        the chain without 22000019 00064214 .. (A frame).
  noc0:        the chain without 88a73804 00c80508 .. (A frame).
Read 292 bytes.  Wipe first.

    python3 -I mk489.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402
import mk488  # noqa: E402

W = mk488.WORD
W0C0000174002A002 = [0x0C000017, 0x4002A002, 0xC0504800]


def chain(skip):
    return [x for q, w in mk488.WORDS if q != skip for x in w]


def ycell(v):
    return K.asm(*K.load24(9, v)) + K.store(9, 0x1700) + [K.NOP] + K.asm("lde e2, #0x1700") + [K.NOP]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("1acb_%s_%d" % (f, p), W0C0000174002A002, f == "B", p) for f in "AB" for p in (0, 1)]
    rows += [("bb_%04x" % v, ycell(v) + W[0x2200001900064214], False, 0) for v in (0, 1, 0x8000, 0xFFFF)]
    rows += [("ac0_1", W[0x88A7380400C80508], False, 1), ("ab5_1", W[0x0884C80420000501], False, 1)]
    rows += [("nobb", chain(0x2200001900064214), False, 0), ("noc0", chain(0x88A7380400C80508), False, 0)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w + [K.NOP] + mk476.E1S9, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out489"))
