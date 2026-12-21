"""Four-hundred-and-forty-fifth round: AAC 0x1C4A to 0x1C5F and 0x1F26 to 0x1F48.

ck52: 0x1C43 matches but 0x1C5F does not (s3, s8, e4, R2, A1, p1, p3); x17 runs 0x1C4A's
jump to 0x1F38 and the branches back through 0x1F26.  A sweep: each word alone, census.py's _a frame, gen.py (A) and
shifted (B) seeds, p all 0 (0) and all 1 (1).  PRED.txt alongside.
  QQQQ_S_P  word at AAC q 0xQQQQ, seeds S, p all P.
Read 292 bytes.  Wipe first.

    python3 -I mk439.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk411  # noqa: E402

WORDS = [
    (0x1C4A, [0x00000003, 0x0BB80000, 0x1F806000, 0x08000001, 0x000EC000, 0x0020FF00]),
    (0x1C50, [0x1C025515, 0x280019A2]),
    (0x1C52, [0x9C600018, 0x00001007, 0x40004000, 0xC6008001]),
    (0x1C56, [0x40C00688]),
    (0x1C57, [0x08167808]),
    (0x1C58, [0x44025526]),
    (0x1C59, [0x4080028A]),
    (0x1C5A, [0x40C00628]),
    (0x1C5B, [0x50144830, 0x4416022C]),
    (0x1C5D, [0x50344890, 0x4016022C]),
    (0x1C5F, [0x4080028A]),
    (0x1F26, [0x04004008]),
    (0x1F27, [0x40000005]),
    (0x1F28, [0x40000005]),
    (0x1F29, [0x00025536, 0x01080002, 0x81FA6400]),
    (0x1F2C, [0xCA60004B]),
    (0x1F2D, [0x40C00688]),
    (0x1F2E, [0x07C00012, 0x22080020]),
    (0x1F30, [0x04003808]),
    (0x1F31, [0x04001808]),
    (0x1F32, [0x50025526]),
    (0x1F33, [0xCA60006B]),
    (0x1F34, [0x403FA4EB]),
    (0x1F35, [0x40C00688]),
    (0x1F36, [0x40000005]),
    (0x1F37, [0xCA60002B]),
    (0x1F38, [0x0C004008]),
    (0x1F39, [0x40000005]),
    (0x1F3A, [0x40000005]),
    (0x1F3B, [0x80025516, 0x01080000, 0x81FA3800]),
    (0x1F3E, [0xCB00004B]),
    (0x1F3F, [0x42000628]),
    (0x1F40, [0x07C00012, 0x26080028]),
    (0x1F42, [0x0C003808]),
    (0x1F43, [0x0C001808]),
    (0x1F44, [0x44025506]),
    (0x1F45, [0xCB00006B]),
    (0x1F46, [0x403FA22B]),
    (0x1F47, [0x42000628]),
    (0x1F48, [0x40000005]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, s, p), mk411.kit(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out445"))
