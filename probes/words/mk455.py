"""Four-hundred-and-fifty-fifth round: what 07c00012 22084000's p1 clear reads.

ck58: p1 is 1 at 07c00012 22084000's arrival and 0 at 00029dd6 0178000b ..'s (silicon); kit 454's p all 0 / 1 frames
left p1 as it was.  Each file is 07c00012 22084000 (x12 07c00012 22084000) from the route's registers there
(kit 453's frame after 80000136 82140000 ..: e1 = R2 = 9, A1 = 0x800; p2, p4, p5, p7, p9, p14 clear):
"one" as is, p_K with one of those p set to 1, "e1" with e1 = 0x12A9.  Read 292 bytes.  Wipe first.

    python3 -I mk455.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk443  # noqa: E402
import mk452  # noqa: E402

C63 = [0x07C00012, 0x22084000]
ROUTE_P0 = (2, 4, 5, 7, 9, 14)


def kit(e1=9, p0=ROUTE_P0):
    s = mk443.bump(mk452.S, 2, 0)
    e = mk443.bump(mk443.bump(mk452.E, 0, e1), 3, 0x22C5)
    r = mk443.bump(mk452.R, 1, 9)
    a = mk443.bump(mk443.bump(mk452.A, 0, 0x800), 14, 0)
    body, _ = mk443.C.dump_a()
    mk443.P0 = p0
    return mk443.frame(s, e, r, a) + C63 + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("one", kit())] + [("p%d" % k, kit(p0=tuple(x for x in ROUTE_P0 if x != k))) for k in ROUTE_P0]
    rows.append(("e1", kit(e1=0x12A9)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out455"))
