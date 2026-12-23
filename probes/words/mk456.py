"""Four-hundred-and-fifty-sixth round: 07c00012 22084000's cond 30 on A1.

Kit 455: from the route (A1 = 0x800) 07c00012 22084000 writes p1 <- 0 whatever the p and e1; kit 454's
seeds (A1 = 0x210, 0x108) gave 1.  07c00012 22084000 is 1521's x12 tst: p1 <- cond 30 of A1 - 0, which x17
reads as A1 != 0.  Each file is kit 455's "one" with A1 = the row's value (a_VVVV).  Read 292
bytes.  Wipe first.

    python3 -I mk456.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk443  # noqa: E402
import mk452  # noqa: E402
import mk455  # noqa: E402

VALUES = [0x0, 0x1, 0x210, 0x400, 0x7FF, 0x800, 0x801, 0xC00, 0xFFF, 0x1000, 0x1800, 0x4000, 0x7FFF, 0x8000, 0xF800, 0xFFFF]


def kit(a1):
    s = mk443.bump(mk452.S, 2, 0)
    e = mk443.bump(mk443.bump(mk452.E, 0, 9), 3, 0x22C5)
    r = mk443.bump(mk452.R, 1, 9)
    a = mk443.bump(mk443.bump(mk452.A, 0, a1), 14, 0)
    body, _ = mk443.C.dump_a()
    mk443.P0 = mk455.ROUTE_P0
    return mk443.frame(s, e, r, a) + mk455.C63 + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("a_%04x" % v, kit(v)) for v in VALUES]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out456"))
