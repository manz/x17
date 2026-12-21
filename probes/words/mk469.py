"""Four-hundred-and-sixty-ninth round: AAC 0x1D3D to 0x1D67, word by word.

With 1612 the route leaves 0x1CD8's loop and stops at 0x1D3D; 0x1D49, 0x1D4C, 0x1D5B, 0x1D63
and 0x1D67 have no form either.  Kit 463's
frame for each word (alone, A / B seeds, p all 0 / 1; Y:[e_k] = 0x0A00 + k / 0x0D00 + k,
X:[A_k] = 0x0E0000 + k).  QQQQ_S_P.  Read 292 bytes.  Wipe first.

    python3 -I mk469.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402

WORDS = [
    (0x1D3D, [0x080711F7, 0xD802A011, 0xCA055D40]),
    (0x1D40, [0xAC8491F7, 0x0002A005, 0xCA006802]),
    (0x1D43, [0x5C02D1F5, 0xA1600082]),
    (0x1D45, [0x3805A9F5, 0xA1600301]),
    (0x1D47, [0xC40631F5, 0xA1600101]),
    (0x1D49, [0x388729F7, 0xC002A007, 0xDC007401]),
    (0x1D4C, [0x2017E9F3, 0xA8018000]),
    (0x1D4E, [0x200279F7, 0x4002A004, 0xD8005400]),
    (0x1D51, [0xC886E9F5, 0xA1600102]),
    (0x1D53, [0x9E000019, 0xB0048BF1, 0x00C60000, 0x00018060]),
    (0x1D57, [0x1E000019, 0xE0048CD3, 0x00CC0000, 0x00030048]),
    (0x1D5B, [0x9E000019, 0x400404D4, 0x00D20000, 0x00048048]),
    (0x1D5F, [0x9E000019, 0xB00487A3, 0x00CE0000, 0x00038038]),
    (0x1D63, [0x8480B1F9, 0x9F680002, 0x80D40001, 0xC0050000]),
    (0x1D67, [0x1E000019, 0x40040478, 0x00E00000, 0x00080008]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, s, p), mk463.kit(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out469"))
