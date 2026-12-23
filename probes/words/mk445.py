"""Four-hundred-and-forty-fifth round: a run of words and a run of words.

ck52: 017519c0 00000088 .. matches but 4080028a does not (s3, s8, e4, R2, A1, p1, p3); x17 runs 00000003 0bb80000 ..'s
jump to 0c004008 and the branches back through 04004008.  A sweep: each word alone, census.py's _a frame, gen.py (A) and
shifted (B) seeds, p all 0 (0) and all 1 (1).  PRED.txt alongside.
  QQQQ_S_P  word at 0xQQQQ, seeds S, p all P.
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
    (0x000000030BB80000, [0x00000003, 0x0BB80000, 0x1F806000, 0x08000001, 0x000EC000, 0x0020FF00]),
    (0x1C025515280019A2, [0x1C025515, 0x280019A2]),
    (0x9C60001800001007, [0x9C600018, 0x00001007, 0x40004000, 0xC6008001]),
    (0x40C0068801, [0x40C00688]),
    (0x08167808, [0x08167808]),
    (0x44025526, [0x44025526]),
    (0x4080028A, [0x4080028A]),
    (0x40C0062802, [0x40C00628]),
    (0x501448304416022C, [0x50144830, 0x4416022C]),
    (0x503448904016022C, [0x50344890, 0x4016022C]),
    (0x4080028A01, [0x4080028A]),
    (0x04004008, [0x04004008]),
    (0x4000000514A, [0x40000005]),
    (0x4000000514B, [0x40000005]),
    (0x0002553601080002, [0x00025536, 0x01080002, 0x81FA6400]),
    (0xCA60004B, [0xCA60004B]),
    (0x40C0068802, [0x40C00688]),
    (0x07C0001222080020, [0x07C00012, 0x22080020]),
    (0x0400380802, [0x04003808]),
    (0x0400180802, [0x04001808]),
    (0x50025526, [0x50025526]),
    (0xCA60006B, [0xCA60006B]),
    (0x403FA4EB, [0x403FA4EB]),
    (0x40C0068803, [0x40C00688]),
    (0x4000000514C, [0x40000005]),
    (0xCA60002B01, [0xCA60002B]),
    (0x0C004008, [0x0C004008]),
    (0x4000000514D, [0x40000005]),
    (0x4000000514E, [0x40000005]),
    (0x8002551601080000, [0x80025516, 0x01080000, 0x81FA3800]),
    (0xCB00004B, [0xCB00004B]),
    (0x4200062801, [0x42000628]),
    (0x07C0001226080028, [0x07C00012, 0x26080028]),
    (0x0C003808, [0x0C003808]),
    (0x0C00180801, [0x0C001808]),
    (0x44025506, [0x44025506]),
    (0xCB00006B, [0xCB00006B]),
    (0x403FA22B, [0x403FA22B]),
    (0x4200062802, [0x42000628]),
    (0x4000000514F, [0x40000005]),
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
