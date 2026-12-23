"""Four-hundred-and-sixty-seventh round: a run of words, word by word.

With 1607 the route leaves b4000017 b802a016 ..'s loop and stops at 00000019 a000e810 ..; 00000002 00002118 .., 1c400018 12373502 .., 10000013 a809a131,
00000016 82040000 .., 1c400018 12373307 .. and 80e00019 30043004 .. have no form either.  Kit 463's
frame for each word (alone, A / B seeds, p all 0 / 1; Y:[e_k] = 0x0A00 + k / 0x0D00 + k,
X:[A_k] = 0x0E0000 + k).  QQQQ_S_P.  Read 292 bytes.  Wipe first.

    python3 -I mk467.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402

WORDS = [
    (0x88F0000400000500, [0x88F00004, 0x00000500, 0x01560000, 0x0808000A, 0x00182810, 0x03404000]),
    (0x1800008FA0094118, [0x1800008F, 0xA0094118]),
    (0x0000000300002008, [0x00000003, 0x00002008, 0x014E0A42, 0x08202407, 0x00040B40, 0x30200130]),
    (0x00000019A000E810, [0x00000019, 0xA000E810, 0x22100A68, 0xC823A030]),
    (0x0000000200002118, [0x00000002, 0x00002118, 0x008C0262, 0x18001CE5, 0x00001B18, 0x00401800]),
    (0x1C40001812373502, [0x1C400018, 0x12373502, 0x24350226, 0xE65301E4]),
    (0x4035700A, [0x4035700A]),
    (0xA40000172002A004C0005C01, [0xA4000017, 0x2002A004, 0xC0005C01]),
    (0x0000000200002000000002E4, [0x00000002, 0x00002000, 0x000002E4, 0x00000000, 0x80120280, 0x00010201]),
    (0x10000013A809A131, [0x10000013, 0xA809A131]),
    (0x0000001682040000, [0x00000016, 0x82040000, 0xC00748E6]),
    (0x1C40001812373307, [0x1C400018, 0x12373307, 0x63320005, 0xE60701E6]),
    (0x80E0001930043004, [0x80E00019, 0x30043004, 0x04DC0000, 0x06048000]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, s, p), mk463.kit(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out467"))
