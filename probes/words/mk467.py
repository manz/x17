"""Four-hundred-and-sixty-seventh round: AAC 0x1CBC to 0x1CEB, word by word.

With 1607 the route leaves 0x1C8C's loop and stops at 0x1CCA; 0x1CCE, 0x1CD4, 0x1CE2,
0x1CE4, 0x1CE7 and 0x1CEB have no form either.  Kit 463's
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
    (0x1CBC, [0x88F00004, 0x00000500, 0x01560000, 0x0808000A, 0x00182810, 0x03404000]),
    (0x1CC2, [0x1800008F, 0xA0094118]),
    (0x1CC4, [0x00000003, 0x00002008, 0x014E0A42, 0x08202407, 0x00040B40, 0x30200130]),
    (0x1CCA, [0x00000019, 0xA000E810, 0x22100A68, 0xC823A030]),
    (0x1CCE, [0x00000002, 0x00002118, 0x008C0262, 0x18001CE5, 0x00001B18, 0x00401800]),
    (0x1CD4, [0x1C400018, 0x12373502, 0x24350226, 0xE65301E4]),
    (0x1CD8, [0x4035700A]),
    (0x1CD9, [0xA4000017, 0x2002A004, 0xC0005C01]),
    (0x1CDC, [0x00000002, 0x00002000, 0x000002E4, 0x00000000, 0x80120280, 0x00010201]),
    (0x1CE2, [0x10000013, 0xA809A131]),
    (0x1CE4, [0x00000016, 0x82040000, 0xC00748E6]),
    (0x1CE7, [0x1C400018, 0x12373307, 0x63320005, 0xE60701E6]),
    (0x1CEB, [0x80E00019, 0x30043004, 0x04DC0000, 0x06048000]),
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
