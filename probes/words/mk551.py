"""Five-hundred-and-fifty-first round: is 00000419 53304000 ..'s p2 the sign of s2, and what 00000019 06a00700 ..'s p8 tests.

Kit 550: 00000419 53304000 .. writes p2 0 in the route's state (s2 0xFFFFFF, s4 4, s8 1, s11 2, its A values) and
1 in every other row, whatever the stream; s2 is the route's only negative s.  00000019 06a00700 .. (00000019
06a00700 81020000 41e78002) names p8 the same way and always read 1.  Kit 463's frame A and dump,
no stream (kit 547 ran the word so), p all 0:
  s<k>n: frame A, only s<k> 0xFFFFFF (k 1 .. 15).   (Both words: 45f_, 19f0_.)
  v<V>: frame A, only s2 = V.
  r: the route's state; r_s2z / r_s4z / r_s8z / r_s11z: with that s 0; r_az: with every A 0.
  ra: frame A's s with the route's A.
Read 292 bytes.  Wipe first.

    python3 -I mk551.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk550  # noqa: E402

W45F = mk550.WORD
W0000001906A00700 = [0x00000019, 0x06A00700, 0x81020000, 0x41E78002]
NEG = 0xFFFFFF
VALUES = (0x800000, 0x7FFFFF, 0x800001, 0xFF8000, 0x008000, 1, 0)


def load(vals):
    return [w for k, v in vals for w in K.asm(*K.load24(k, v))]


def areg(vals):
    return [w for k in range(1, 16) if k != 13 for w in mk550.lda(k, vals.get(k, 0))]


def state(s, a):
    return load([(k, s.get(k, 0)) for k in range(1, 16)]) + areg(a)


def rows():
    out = []
    for n, w in (("45f", W45F), ("0000001906a00700", W0000001906A00700)):
        out += [("%s_s%dn" % (n, k), load([(k, NEG)]), w) for k in range(1, 16)]
    s, a = mk550.ROUTE_S, mk550.ROUTE_A
    out += [("0000041953304000_v%06x" % v, load([(2, v)]), W45F) for v in VALUES]
    for n, w in (("45f", W45F), ("0000001906a00700", W0000001906A00700)):
        out += [(n + "_r", state(s, a), w), (n + "_r_az", state(s, {}), w), (n + "_ra", areg(a), w)]
        out += [("%s_r_s%dz" % (n, k), state({j: v for j, v in s.items() if j != k}, a), w) for k in s]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, pre, w) in enumerate(rows(), 1):
            K.write(out, name, mk463.kit(pre + [K.NOP] * 2 + w, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out551"))
