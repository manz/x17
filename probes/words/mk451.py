"""Four-hundred-and-fifty-first round: 017519c0 00000088 ..'s p3 clear, A registers and p.

Kit 450: no single s, e or R the route holds at 0 keeps p3 = 1 when set to its seed.  Kit 444's
seed frames (p all 1) kept p3 = 1; the route has p4, p5, p7, p9, p14 = 0.  Each file is kit 449's
"one" with one change: an A the route holds at 0 set to 0x0123 + 0x100 * k (a_K), or one of the
route's clear p set to 1 (p_K).  Read 292 bytes.  Wipe first.

    python3 -I mk451.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk443  # noqa: E402
import mk449  # noqa: E402

ROUTE_P0 = (4, 5, 7, 9, 14)


def kit(a=mk449.A, p0=ROUTE_P0):
    body, _ = mk443.C.dump_a()
    mk443.P0 = p0
    w = mk443.frame(mk449.S, mk449.E, mk449.R, a)
    return w + mk449.C43 + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("one", kit())]
    for k in range(1, 16):
        if mk449.A[k - 1] == 0:
            rows.append(("a%d" % k, kit(a=mk443.bump(mk449.A, k - 1, 0x100 * k + 0x23))))
    for k in ROUTE_P0:
        rows.append(("p%d" % k, kit(p0=tuple(x for x in ROUTE_P0 if x != k))))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out451"))
