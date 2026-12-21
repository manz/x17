"""Three-hundred-and-ninety-first round: AAC's route words 0xCB0..0xD48 and 0xCA6's p2 in order.

ck23: the state entering 0xCA6 matches silicon, but at 0xCB0 p2 = 1 where 0xCA6 alone clears it
(kit 390); and between 0xCB0 and 0xD47 e13 0x30 -> 0x2F and R13 0xE0 -> 0x2F on silicon, through
words the census has not run yet.  census.py's _a frame, p all P.
  one_QQQQ_S_P   the word at AAC q 0xQQQQ alone, seeds S (A gen.py, B shifted).
  seq_N_S_P      route words in order, straight-line (no jumps in that stretch):
                   1 0xCA6 0xCAC        2 0xCA6 0xCAC 0xCAE      3 0xCAC 0xCAE
                   4 0xC9E 0xCA2 0xCA6 0xCAC 0xCAE 0xCB0 0xCB2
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
    0xC9E: [0x00028A38, 0x66740000, 0x000000A6, 0x4E229380],
    0xCA2: [0x00400018, 0x19C28000, 0x0002A500, 0x0E003800],
    0xCA6: [0x00000162, 0x00000000, 0x00044000, 0x38000000, 0x08000810, 0x300410AC],
    0xCAC: [0x0BCD20B2, 0x23B80068],
    0xCAE: [0x0BC000D2, 0x2AF80388],
    0xCB0: [0x9C04E955, 0x2200298B],
    0xCB2: [0x402DAEE7],
    0xCB7: [0x400038E9],
    0x16E6: [0x0BC00012, 0x2A080078],
    0x16E8: [0x0BC00012, 0x36080070],
    0x1734: [0x090A09CB],
    0xD47: [0x4A6FA167],
    0xD48: [0x02CD35F2, 0xA0100001],
}
ONE = (0xCB2, 0xCB7, 0x16E6, 0x16E8, 0x1734, 0xD47, 0xD48)
SEQ = ((0xCA6, 0xCAC), (0xCA6, 0xCAC, 0xCAE), (0xCAC, 0xCAE), (0xC9E, 0xCA2, 0xCA6, 0xCAC, 0xCAE, 0xCB0, 0xCB2))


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
