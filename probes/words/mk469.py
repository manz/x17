"""Four-hundred-and-sixty-ninth round: a run of words, word by word.

With 1612 the route leaves 4035700a's loop and stops at 080711f7 d802a011 ..; 388729f7 c002a007 .., 2017e9f3 a8018000, 9e000019 400404d4 .., 8480b1f9 9f680002 ..
and 1e000019 40040478 .. have no form either.  Kit 463's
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
    (0x080711F7D802A011, [0x080711F7, 0xD802A011, 0xCA055D40]),
    (0xAC8491F70002A005, [0xAC8491F7, 0x0002A005, 0xCA006802]),
    (0x5C02D1F5A1600082, [0x5C02D1F5, 0xA1600082]),
    (0x3805A9F5A1600301, [0x3805A9F5, 0xA1600301]),
    (0xC40631F5A1600101, [0xC40631F5, 0xA1600101]),
    (0x388729F7C002A007, [0x388729F7, 0xC002A007, 0xDC007401]),
    (0x2017E9F3A8018000, [0x2017E9F3, 0xA8018000]),
    (0x200279F74002A004, [0x200279F7, 0x4002A004, 0xD8005400]),
    (0xC886E9F5A1600102, [0xC886E9F5, 0xA1600102]),
    (0x9E000019B0048BF1, [0x9E000019, 0xB0048BF1, 0x00C60000, 0x00018060]),
    (0x1E000019E0048CD3, [0x1E000019, 0xE0048CD3, 0x00CC0000, 0x00030048]),
    (0x9E000019400404D4, [0x9E000019, 0x400404D4, 0x00D20000, 0x00048048]),
    (0x9E000019B00487A3, [0x9E000019, 0xB00487A3, 0x00CE0000, 0x00038038]),
    (0x8480B1F99F680002, [0x8480B1F9, 0x9F680002, 0x80D40001, 0xC0050000]),
    (0x1E00001940040478, [0x1E000019, 0x40040478, 0x00E00000, 0x00080008]),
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
