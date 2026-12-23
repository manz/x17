"""Four-hundred-and-seventieth round: where 18f001c4 2000f501 ..'s A8 and 98f00004 00000501 ..'s A14 come from.

Kit 468 read A8 <- 0x11C2 at 18f001c4 2000f501 .. and A14 <- 0x11C3 at 98f00004 00000501 .. under both seed frames, while ck68
has 0x7FF / 0x800 on the route.  The init leaves A17 = 0x11C3 and A18 = 0x11C4, which the kits
don't seed: A8 <- A17 - 1 and A14 <- A17 would fit both.  Kit 463's A frame, p all 0, with
A17 / A18 planted (lda) after the seeds:
  QQQQ_a  A17 = 0x0800, A18 = 0x0900
  QQQQ_b  A17 = 0x1234, A18 = 0x0900
  QQQQ_c  A17 = 0x1234, A18 = 0x2345
Read 292 bytes.  Wipe first.

    python3 -I mk470.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import census as C  # noqa: E402
import mk461  # noqa: E402
import mk463  # noqa: E402

WORDS = [
    (0x18F001C42000F501, [0x18F001C4, 0x2000F501, 0x005004A6, 0x00000011, 0xC8000000, 0x01000D80]),
    (0x98F0000400000501, [0x98F00004, 0x00000501, 0x015C0000, 0x00000011, 0x00162810, 0x01404000]),
]
ROWS = [("a", 0x0800, 0x0900), ("b", 0x1234, 0x0900), ("c", 0x1234, 0x2345)]


def kit(words, a17, a18):
    w = mk463.xplants(False) + mk461.plant(False) + C.seeds(False) + K.asm(*K.p_all(0))
    w += K.asm("lda A17, #%#x" % a17, "lda A18, #%#x" % a18) + [K.NOP] + words + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s" % (q, t), kit(w, a17, a18)) for q, w in WORDS for t, a17, a18 in ROWS]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out470"))
