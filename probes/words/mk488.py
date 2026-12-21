"""Four-hundred-and-eighty-eighth round: the e1 / e3 / A1 writes of AAC 0x1AB4..0x1AC0.

ck91 (0x1AC6): silicon e1 0x14E7, e3 0x1A00 (untouched since 0x14B1), A1 0, where x17 has
e1 0x1096, e3 0x14E7, A1 0x1484: x17 puts 0x1AB5's and 0x1AC0's results in e3 and 0x1ABB's in e1.
Kit 463's A / B frames, p all 0, then kit 476's s9 <- e1 copy (s9 = e1 after the words):
  QQQQ_A / QQQQ_B: the word alone.
  chain_A / chain_B: the image's 0x1AB4..0x1AC5 (lda A1; 0x1AB5; 0x1ABB; lde e2; 0x1AC0).
Read 292 bytes.  Wipe first.

    python3 -I mk488.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

WORDS = [
    (0x1AB4, [0x40229086]),
    (0x1AB5, [0x0884C804, 0x20000501, 0x00020000, 0x10000000, 0x00020000, 0x03C40000]),
    (0x1ABB, [0x22000019, 0x00064214, 0x884B2008, 0x25E08002]),
    (0x1ABF, [0x48029E46]),
    (0x1AC0, [0x88A73804, 0x00C80508, 0x18040000, 0x08080000, 0x00000000, 0x03040000]),
]
WORD = dict(WORDS)


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x" % q, w) for q, w in WORDS if q != 0x1ABF]
    rows.append(("chain", [x for _, w in WORDS for x in w]))
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, w in rows:
            for fr in "AB":
                i += 1
                K.write(out, "%s_%s" % (name, fr), mk463.kit(w + [K.NOP] + mk476.E1S9, fr == "B", 0))
                f.write("%d %s_%s one 292\n" % (i, name, fr))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out488"))
