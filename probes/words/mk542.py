"""Five-hundred-and-forty-second round: packet 1 a run of words.

Kit 541's survey, next stretch: x17 stops at 40800236 00046200 .. (40800236 00046200 e0250034, no form).  Each
word alone in kit 463's frames with its dump:
  <q>_A_0, <q>_B_1: the word (40800236 00046200 .. in all four frames);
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
    (0x4080023600046200, [0x40800236, 0x00046200, 0xE0250034]),
    (0x4600000E73040660, [0x4600000E, 0x73040660]),
    (0x8000001617040005, [0x80000016, 0x17040005, 0x40016000]),
    (0x80A5D84F20000084, [0x80A5D84F, 0x20000084]),
    (0x20C5D7EF2000002401, [0x20C5D7EF, 0x20000024]),
    (0x0000001906A00700, [0x00000019, 0x06A00700, 0x81020000, 0x41E78002]),
    (0x000211B060248341, [0x000211B0, 0x60248341]),
    (0x0802383030D80000, [0x08023830, 0x30D80000]),
    (0x000211CFB2700029, [0x000211CF, 0xB2700029]),
    (0x180295102A780000, [0x18029510, 0x2A780000]),
    (0x0002115060248323, [0x00021150, 0x60248323]),
    (0x6002118F20C98000, [0x6002118F, 0x20C98000]),
    (0x420293AFA4500000, [0x420293AF, 0xA4500000]),
    (0x0085D73942142000, [0x0085D739, 0x42142000, 0x01C20020, 0x00000000]),
    (0x2285D70F20838202, [0x2285D70F, 0x20838202]),
    (0x9C85D7B520838C00, [0x9C85D7B5, 0x20838C00]),
    (0x2085D78F20838064, [0x2085D78F, 0x20838064]),
    (0x9C85D7D520839400, [0x9C85D7D5, 0x20839400]),
    (0x2085D76F208380A4, [0x2085D76F, 0x208380A4]),
    (0x2085D74F20838084, [0x2085D74F, 0x20838084]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for q, w in WORDS:
        frames = [("A", 0), ("A", 1), ("B", 0), ("B", 1)] if q == 0x4080023600046200 else [("A", 0), ("B", 1)]
        rows += [("%04x_%s_%d" % (q, f, p), mk463.kit(w, f == "B", p)) for f, p in frames]
        rows.append(("%04x_e" % q, mk463.kit(w + [K.NOP] + mk476.E1S9, False, 0)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out542"))
