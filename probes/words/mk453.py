"""Four-hundred-and-fifty-third round: 80000136 82140000 40004080.

With 1592 and 1593 the route matches silicon through 4080028a (ck55) and stops at 80000136 82140000 .., a word
x17 has no form for.  Rows: the word alone on gen.py (A) and shifted (B) seeds, p all 0 / 1
(QQQQ_S_P, kit 445's shape), and "route": the word from the route's registers at 80000136 82140000 ..
(kit 452's frame after 9c600018 00001007 .. to 4080028a).  Read 292 bytes.  Wipe first.

    python3 -I mk453.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk411  # noqa: E402
import mk443  # noqa: E402
import mk452  # noqa: E402

C60 = [0x80000136, 0x82140000, 0x40004080]


def route():
    s = mk443.bump(mk452.S, 2, 0)
    e = mk443.bump(mk443.bump(mk452.E, 0, 0x12A9), 3, 0x22C5)
    r = mk443.bump(mk452.R, 1, 0x400)
    a = mk443.bump(mk443.bump(mk452.A, 0, 0x400), 14, 0)
    body, _ = mk443.C.dump_a()
    mk443.P0 = (2, 4, 5, 7, 9, 14)
    return mk443.frame(s, e, r, a) + C60 + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("1c60_%s_%d" % (s, p), mk411.kit(C60, s == "B", p)) for s in "AB" for p in (0, 1)]
    rows.append(("route", route()))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out453"))
