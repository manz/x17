"""Five-hundred-and-fifty-second round: is 00000419 53304000 ..'s p2 (A15 != 1).

Kit 551: the route's A values alone turn 00000419 53304000 ..'s p2 to 0; its s values do not enter.  A15 is the
three stream bits c0000016 00040007 .. read (1 on the route) and A9 is 1 too.  Kit 463's frame A and dump, p all
0, no stream:
  45f_A<k>one: only A<k> 1 (k 1 .. 15 but 13).
  45f_v<V>: only A15 = V, 0 .. 7, 0xFFFF, 0x101.
  45f_r_A9z / r_A15z / r_A15t: the route's A with A9 0, A15 0, A15 2.
  19f0_A<k>one: 00000019 06a00700 .. (p8), only A<k> 1.
Read 292 bytes.  Wipe first.

    python3 -I mk552.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk550  # noqa: E402
import mk551  # noqa: E402

KS = [k for k in range(1, 16) if k != 13]


def rows():
    f45, f19, lda, a = mk551.W45F, mk551.W0000001906A00700, mk550.lda, mk550.ROUTE_A
    out = [("0000041953304000_A15one", lda(15, 1), f45), ("0000041953304000_A9one", lda(9, 1), f45)]
    out += [("0000041953304000_v%04x" % v, lda(15, v), f45) for v in (0, 1, 2, 3, 4, 5, 6, 7, 0xFFFF, 0x101)]
    out += [("0000041953304000_r_" + n, mk551.areg({**a, k: v}), f45) for n, k, v in (("A9z", 9, 0), ("A15z", 15, 0), ("A15t", 15, 2))]
    out += [("0000041953304000_A%done" % k, lda(k, 1), f45) for k in KS if k not in (9, 15)]
    return out + [("0000001906a00700_A%done" % k, lda(k, 1), f19) for k in KS]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, pre, w) in enumerate(rows(), 1):
            K.write(out, name, mk463.kit(pre + [K.NOP] * 2 + w, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out552"))
