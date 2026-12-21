"""Four-hundred-and-forty-fourth round: every AAC route word from 0x1C05 to 0x1C43.

ck51: inside 0x142E's call (1588) 0x1C04 matches and 0x1C43 does not (e1 0x2E8D, s15
0x11C3, p2 1 on silicon).  A sweep: each word alone, census.py's _a frame, gen.py (A) and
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
    (0x1C05, [0x420291AF, 0xA6500000]),
    (0x1C07, [0x4202924F, 0xA8500000]),
    (0x1C09, [0x4202918F, 0xA2500000]),
    (0x1C0B, [0x420291CF, 0xA4500000]),
    (0x1C0D, [0x4202920F, 0xAA500000]),
    (0x1C0F, [0x4202926F, 0xAC500000]),
    (0x1C11, [0x420291EF, 0xB0500000]),
    (0x1C13, [0x420290CF, 0xAE500000]),
    (0x1C15, [0x420290EF, 0xBC500000]),
    (0x1C17, [0x4202910F, 0xB4500000]),
    (0x1C19, [0x4202912F, 0xB8500000]),
    (0x1C1B, [0x4202914F, 0xBA500000]),
    (0x1C1D, [0x4202916F, 0xB6500000]),
    (0x1C1F, [0x43E00019, 0x08010000, 0x00001B24, 0x68580000]),
    (0x1C23, [0x07C00012, 0x24080000]),
    (0x1C25, [0x07C00012, 0x28080018]),
    (0x1C27, [0x07C00012, 0x22080030]),
    (0x1C29, [0x07C00012, 0x26080008]),
    (0x1C2B, [0x4405D186]),
    (0x1C2C, [0x9C05D455, 0x2BE39990]),
    (0x1C2E, [0x00000003, 0x00000080, 0x07806000, 0x00000001, 0x0008D078, 0x20D00100]),
    (0x1C34, [0x9C05D4B5, 0x29E3A190]),
    (0x1C36, [0x00000003, 0x00000100, 0x07804000, 0x02800001, 0x000AD078, 0x20000100]),
    (0x1C3C, [0x017469C0, 0x00000008, 0x288140C0, 0x00000220, 0x5011E020, 0x06800030, 0x0000F004]),
    (0x1C43, [0x017519C0, 0x00000088, 0x0180C0C0, 0x00000000, 0x5511E020, 0x07000038, 0x0000F004]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, s, p), mk411.kit(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out444"))
