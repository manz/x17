"""Five-hundred-and-twelfth round: AAC 0x1339 .. 0x1347.

After 1651 x17 matches silicon at 0x1335 (ck105, ck113: one arrival) but not at 0x134D
(ck104): 0x1339's bcc, 0x133C and 0x1347 (undecodable) and 0x1343's x19.mac all run (mk91).  Kit 463's A / B frames, p all 0 / 1, then kit 476's
s9 <- e1 copy:
  1339 / 133c / 1343 / 1347 _<f>_<p>: the word alone.
Read 292 bytes.  Wipe first.

    python3 -I mk512.py [OUTDIR]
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
    (0x1339, [0x08E10010, 0x62460000]),
    (0x133C, [0x00001000, 0x02C80000, 0x00300000, 0x00C00003, 0x60A20080, 0x00000012, 0x00006502]),
    (0x1343, [0x00000019, 0x0002A000, 0x201800EA, 0xC0160300]),
    (0x1347, [0xB0040004, 0x0002A500, 0x004800CA, 0x00300004, 0x00000000, 0x41000000]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, f, p), w, f == "B", p) for q, w in WORDS for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w + [K.NOP] + mk476.E1S9, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out512"))
