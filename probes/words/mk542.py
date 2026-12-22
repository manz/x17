"""Five-hundred-and-forty-second round: AAC packet 1 from 0x19CE to 0x1FF4.

Kit 541's survey, next stretch: x17 stops at 0x1FF4 (40800236 00046200 e0250034, no form).  Each
word alone in kit 463's frames with its dump:
  <q>_A_0, <q>_B_1: the word (0x1FF4 in all four frames);
  <q>_e: frame A, p 0, with kit 476's s9 <- e1 copy before the dump.
Words whose first run jumps are left out.  Read 292 bytes.  Wipe first.

    python3 -I mk542.py [OUTDIR]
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
    (0x1FF4, [0x40800236, 0x00046200, 0xE0250034]),
    (0x19DE, [0x4600000E, 0x73040660]),
    (0xBA6, [0x80000016, 0x17040005, 0x40016000]),
    (0xBAA, [0x80A5D84F, 0x20000084]),
    (0x1A4F, [0x20C5D7EF, 0x20000024]),
    (0x19F0, [0x00000019, 0x06A00700, 0x81020000, 0x41E78002]),
    (0x19F8, [0x000211B0, 0x60248341]),
    (0x19FA, [0x08023830, 0x30D80000]),
    (0x19FC, [0x000211CF, 0xB2700029]),
    (0x19FE, [0x18029510, 0x2A780000]),
    (0x1A00, [0x00021150, 0x60248323]),
    (0x1A02, [0x6002118F, 0x20C98000]),
    (0x1FE2, [0x420293AF, 0xA4500000]),
    (0x1FE4, [0x0085D739, 0x42142000, 0x01C20020, 0x00000000]),
    (0x1FE8, [0x2285D70F, 0x20838202]),
    (0x1FEA, [0x9C85D7B5, 0x20838C00]),
    (0x1FEC, [0x2085D78F, 0x20838064]),
    (0x1FEE, [0x9C85D7D5, 0x20839400]),
    (0x1FF0, [0x2085D76F, 0x208380A4]),
    (0x1FF2, [0x2085D74F, 0x20838084]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for q, w in WORDS:
        frames = [("A", 0), ("A", 1), ("B", 0), ("B", 1)] if q == 0x1FF4 else [("A", 0), ("B", 1)]
        rows += [("%04x_%s_%d" % (q, f, p), mk463.kit(w, f == "B", p)) for f, p in frames]
        rows.append(("%04x_e" % q, mk463.kit(w + [K.NOP] + mk476.E1S9, False, 0)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out542"))
