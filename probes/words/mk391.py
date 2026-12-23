"""Three-hundred-and-ninety-first round: the a run of words and 00000162 00000000 ..'s p2 in order.

ck23: the state entering 00000162 00000000 .. matches silicon, but at 9c04e955 2200298b p2 = 1 where 00000162 00000000 .. alone clears it
(kit 390); and between 9c04e955 2200298b and 4a6fa167 e13 0x30 -> 0x2F and R13 0xE0 -> 0x2F on silicon, through
words the census has not run yet.  census.py's _a frame, p all P.
  one_QQQQ_S_P   the word at 0xQQQQ alone, seeds S (A gen.py, B shifted).
  seq_N_S_P      route words in order, straight-line (no jumps in that stretch):
                   1 00000162 00000000 .. 0bcd20b2 23b80068        2 00000162 00000000 .. 0bcd20b2 23b80068 0bc000d2 2af80388      3 0bcd20b2 23b80068 0bc000d2 2af80388
                   4 00028a38 66740000 .. 00400018 19c28000 .. 00000162 00000000 .. 0bcd20b2 23b80068 0bc000d2 2af80388 9c04e955 2200298b 402daee7
Read 292 bytes.  Wipe first.

    python3 -I mk391.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W = {
    0x00028A3866740000: [0x00028A38, 0x66740000, 0x000000A6, 0x4E229380],
    0x0040001819C28000: [0x00400018, 0x19C28000, 0x0002A500, 0x0E003800],
    0x00000162000000000004400038000000: [0x00000162, 0x00000000, 0x00044000, 0x38000000, 0x08000810, 0x300410AC],
    0x0BCD20B223B80068: [0x0BCD20B2, 0x23B80068],
    0x0BC000D22AF80388: [0x0BC000D2, 0x2AF80388],
    0x9C04E9552200298B: [0x9C04E955, 0x2200298B],
    0x402DAEE7: [0x402DAEE7],
    0x400038E9: [0x400038E9],
    0x0BC000122A08007801: [0x0BC00012, 0x2A080078],
    0x0BC000123608007002: [0x0BC00012, 0x36080070],
    0x090A09CB01: [0x090A09CB],
    0x4A6FA167: [0x4A6FA167],
    0x02CD35F2A0100001: [0x02CD35F2, 0xA0100001],
}
ONE = (0x402DAEE7, 0x400038E9, 0x0BC000122A08007801, 0x0BC000123608007002, 0x090A09CB01, 0x4A6FA167, 0x02CD35F2A0100001)
SEQ = ((0x00000162000000000004400038000000, 0x0BCD20B223B80068), (0x00000162000000000004400038000000, 0x0BCD20B223B80068, 0x0BC000D22AF80388), (0x0BCD20B223B80068, 0x0BC000D22AF80388), (0x00028A3866740000, 0x0040001819C28000, 0x00000162000000000004400038000000, 0x0BCD20B223B80068, 0x0BC000D22AF80388, 0x9C04E9552200298B, 0x402DAEE7))


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("one_%04x" % q, W[q]) for q in ONE]
    rows += [("seq_%d" % (i + 1), [x for q in s for x in W[q]]) for i, s in enumerate(SEQ)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for tag, words in rows:
            for shift, sn in ((False, "A"), (True, "B")):
                for p in (0, 1):
                    i += 1
                    name = "%s_%s_%d" % (tag, sn, p)
                    K.write(out, name, C.kit(words, shift, p, "a")[0])
                    f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out391"))
