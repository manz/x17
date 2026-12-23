"""Four-hundred-and-fifty-second round: what 9c600018 00001007 ..'s p2 clear reads.

ck56: on the route p2 is 1 at 9c600018 00001007 .. and 0 at 40c00688 (everything else matches); kit 445's p all
1 frames kept p2 = 1.  Each file is 9c600018 00001007 .. run from ck56's 9c600018 00001007 .. registers (P0 = p4, p5, p7,
p9, p14 clear), with one of those p set to 1 (p_K); "one" sets none.  Read 292 bytes.  Wipe first.

    python3 -I mk452.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk443  # noqa: E402

S = [0x20, 0x28, 0x0, 0x0, 0x0, 0x0, 0x480, 0x1, 0x2EA3, 0xD00, 0x0, 0x0, 0x0, 0x0, 0x1]
E = [0x2EA3, 0x400, 0x13C8, 0x12A8, 0x12A2, 0x12A6, 0x0, 0x8, 0x0, 0x285A, 0x30, 0x3A0, 0x0, 0xFFFF, 0x0]
R = [0x480, 0x0, 0x0, 0x480, 0x1, 0x22BD, 0x3A0, 0x400, 0x30, 0x0, 0x400, 0x0, 0x110, 0x0, 0x0]
A = [0x0, 0x0, 0x31, 0x480, 0x3A0, 0x13C7, 0x1, 0x0, 0x1, 0x0, 0x2, 0x0, 0x0, 0x0, 0x7]
C52 = [0x9C600018, 0x00001007, 0x40004000, 0xC6008001]
ROUTE_P0 = (4, 5, 7, 9, 14)


def kit(p0=ROUTE_P0):
    body, _ = mk443.C.dump_a()
    mk443.P0 = p0
    return mk443.frame(S, E, R, A) + C52 + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("one", kit())] + [("p%d" % k, kit(tuple(x for x in ROUTE_P0 if x != k))) for k in ROUTE_P0]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out452"))
