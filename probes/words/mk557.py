"""Five-hundred-and-fifty-seventh round: which p 00000003 06000000 ..'s and 00e02ff8 48010004 ..'s jumps read.

1400: 00000003 06000000 10000000 28200000 00000000 00224000 jumps q + 0x180 with p all
clear, not with p all set; its fields say p8 (w5[17:14]), taken when clear.  1401: 00e02ff8 48010004 .. (00e02ff8
48010004 41900001 00000200) jumps q + 0x32 with p all set, not with p all clear.  Packet 3 enters
with p1, p2, p4, p5, p7 clear.  Kit 463's frame A and dump:
  c4_only<k> / c4_not<k>: 00000003 06000000 .. with only p<k> set / all but p<k>, k 8, then the other candidates.
  d4_only<k> / d4_not<k>: 00e02ff8 48010004 .. the same.
  c4_route / d4_route: packet 3's p.
A taken jump leaves the dump cut or empty.  Read 292 bytes.  Wipe first.

    python3 -I mk557.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402

C4 = [0x00000003, 0x06000000, 0x10000000, 0x28200000, 0x00000000, 0x00224000]
D4 = [0x00E02FF8, 0x48010004, 0x41900001, 0x00000200]
ROUTE = (3, 6, 8, 9, 10, 11, 12, 13, 14, 15)


def kit(word, ps):
    return mk463.kit(K.asm(*["x18.pset p%d" % k for k in ps]) + [K.NOP] * 2 + word, False, 0)


def rows():
    out = [("c4_route", kit(C4, ROUTE)), ("d4_route", kit(D4, ROUTE))]
    for n, w, ks in (("c4", C4, (8, 1, 2, 3, 4, 9, 10, 12, 13, 14)), ("d4", D4, (8, 1, 2, 3, 4, 10, 12, 13, 14))):
        for k in ks:
            out += [("%s_only%d" % (n, k), kit(w, (k,))), ("%s_not%d" % (n, k), kit(w, [j for j in range(1, 16) if j != k]))]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out557"))
