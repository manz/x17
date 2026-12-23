"""Five-hundred-and-fifty-third round: 00000003 00300120 .. with two or more of p5, p7, p11, p15 set.

1402: 00000003 00300120 78012000 9a000000 00004831 30324000 writes s6 <- 0, e3 <- e4 - 1, e4 <-
e3 + 1, p9 <- 1; with p all 1 it also cleared most p and moved e1.  Packet 1 enters it with p11
and p15 set.  Kit 463's frame A and dump, only the named p set:
  p5_7, p5_11, .. (pairs), p5_7_11, .. (triples), p5_7_11_15;
  route: packet 1's p (all but p5, p7); route_n11 / route_n15: that without p11 / p15;
  each also as <row>_e, with kit 476's s9 <- e1 copy before the dump.
Read 292 bytes.  Wipe first.

    python3 -I mk553.py [OUTDIR]
"""
import itertools
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

WORD = [0x00000003, 0x00300120, 0x78012000, 0x9A000000, 0x00004831, 0x30324000]
ROUTE = (1, 2, 3, 4, 6, 8, 9, 10, 11, 12, 13, 14, 15)


def sets():
    out = [("route", ROUTE)] + [("route_n%d" % k, tuple(j for j in ROUTE if j != k)) for k in (11, 15)]
    for n in (2, 3, 4):
        out += [("p" + "_".join(map(str, c)), c) for c in itertools.combinations((5, 7, 11, 15), n)]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for name, ps in sets():
        pre = K.asm(*["x18.pset p%d" % k for k in ps]) + [K.NOP]
        rows += [(name, pre + WORD), (name + "_e", pre + WORD + [K.NOP] + mk476.E1S9)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out553"))
