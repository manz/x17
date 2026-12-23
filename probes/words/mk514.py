"""Five-hundred-and-fourteenth round: a run of words.

After 1653 x17 matches silicon at 06c00056 00856000 .. (ck103) but for s7: 00000062 00000040 .. loads X:[0x481], which
x17's 9e000019 b0048bf1 .. filled with 0xD00 from s11, set at 3805a9f5 a1600301 while its X read was 0.  Kit 463's A / B frames, p all 0 / 1, then kit 476's
s9 <- e1 copy:
  1d3d .. 1d53 _<f>_<p>: the word alone.
Read 292 bytes.  Wipe first.

    python3 -I mk514.py [OUTDIR]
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
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, f, p), w, f == "B", p) for q, w in WORDS for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w + [K.NOP] + mk476.E1S9, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out514"))
