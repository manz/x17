"""Five-hundred-and-forty-first round: the AAC words packet 1 runs first.

x17 reaches 0x19CE in packet 1 and stops (4000000e 03748700, no form).  The bundles below run
before it and not in packet 0, so nothing on the route has checked them.  Each alone in kit 463's
frames with its dump:
  <q>_A_0, <q>_B_1: the word (0x19CE in all four frames);
  <q>_e: frame A, p 0, with kit 476's s9 <- e1 copy before the dump (kit 463's starts at e2).
Jumps (0x10E, 0x164, 0x19F, 0x19CC) are left out.  Read 292 bytes.  Wipe first.

    python3 -I mk541.py [OUTDIR]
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
    (0x19CE, [0x4000000E, 0x03748700]),
    (0x101, [0x01A00010, 0x62463000]),
    (0x104, [0x00000014, 0x02816000]),
    (0x106, [0x8C02110F, 0x3A006C00]),
    (0x10A, [0x400211CF, 0xB8700023]),
    (0x115, [0x9D82942E, 0x0C040006]),
    (0x117, [0x6202948F, 0xB8500003]),
    (0x13C, [0x2002120F, 0x21A98000]),
    (0x140, [0x40000019, 0xA002A00C, 0x21C0019B, 0xC0000580]),
    (0x145, [0xD8002819, 0x00004502, 0x0003B000, 0x90000000]),
    (0x14D, [0x00000014, 0x02616800]),
    (0x14F, [0x01800034, 0x32A13000]),
    (0x159, [0x4002114F, 0xBC70002C]),
    (0x15B, [0x9DC293CE, 0x0E040008]),
    (0x15D, [0x01C21036, 0xE0951C00, 0xF8967100]),
    (0x160, [0x000003F9, 0x0C0C5000, 0x003A9000, 0x92000000]),
    (0x166, [0x9D22960E, 0x06040008]),
    (0x168, [0x01821179, 0x90941000, 0x33E20000, 0x13A00801]),
    (0x16C, [0x1D821195, 0x21898069]),
    (0x16F, [0x400211AF, 0xB8700024]),
    (0x173, [0x81429516, 0x70041008, 0xE0A67100]),
    (0x176, [0x80A23876, 0xA0041008, 0xE0467100]),
    (0x179, [0x1D8294AE, 0x0A040009]),
    (0x17F, [0x8002106F, 0xB870002C]),
    (0x183, [0x000001C2, 0x80000040, 0x00014001, 0x40080000, 0x00240818, 0x30021628]),
    (0x189, [0x1C4295D8, 0x00005009, 0x60634000, 0xC4028001]),
    (0x18D, [0x800211EF, 0xA670004C]),
    (0x190, [0x018210F6, 0x20541000, 0xE1367200]),
    (0x194, [0xE402958F, 0xB8500002]),
    (0x196, [0xAA02384F, 0xA2500004]),
    (0x199, [0x00000002, 0x00000000, 0x00001E00, 0x00400000, 0x00240860, 0xC0080200]),
    (0x1A6, [0xC005D9D0, 0x6024822A]),
    (0x213, [0x01000010, 0xA3160000]),
    (0x215, [0x01766800, 0x61CC0088, 0x00000000, 0x00000003, 0xC8100000, 0x07000008, 0x0000B004]),
    (0x21C, [0x60150230, 0x4017B000]),
    (0x220, [0xD60294EF, 0xB4500002]),
    (0x222, [0xC1000034, 0x3200016A]),
    (0x19C5, [0x40E01FEE, 0x00346000]),
    (0x19C7, [0x00000410, 0x80C04000]),
    (0x19C9, [0x03600017, 0x10300780, 0x2000000C]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for q, w in WORDS:
        frames = [("A", 0), ("A", 1), ("B", 0), ("B", 1)] if q == 0x19CE else [("A", 0), ("B", 1)]
        rows += [("%04x_%s_%d" % (q, f, p), mk463.kit(w, f == "B", p)) for f, p in frames]
        rows.append(("%04x_e" % q, mk463.kit(w + [K.NOP] + mk476.E1S9, False, 0)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out541"))
