"""Five-hundred-and-twenty-fourth round: which register 06a00016 00b40034 ..'s jump compares.

Kit 523 is the route inverted: in kit 463's frame the real 06a00016 00040004 .. + 0x136F and mk98's readout
keep 06a00016 00b40034 .. from jumping and mk98's marker (s9 <- 0x5A5) makes it jump; on the route (s9 = 0)
the opposite.  Kit 523's frame (p6 set, 00e00018 08428066 .., 06a00016 00b40034 .., kit 476's s9 <- e1 copy, kit 463's dump)
with one register set just before 00e00018 08428066 ..:
  <pre>_<reg>: pre none (nothing) or real (06a00016 00040004 .. + 0x136F first); reg s9 0 / 0x5A5 / 0x800000 /
  0x7FFFFF, A13 0x14A2, e1 0x3E00, or nothing (keep).
A taken jump leaves the dump (kit 523: 9 halfwords unwritten, then registers).  Read 292 bytes.
Wipe first.

    python3 -I mk524.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402
import mk523  # noqa: E402

REGS = [
    ("keep", []),
    ("s9z", K.asm("ldi s9, #0")),
    ("s9m", K.asm("ldi s9, #0x5A5")),
    ("s9n", K.asm(*K.load24(9, 0x800000))),
    ("s9p", K.asm(*K.load24(9, 0x7FFFFF))),
    ("a13", K.asm("lda A13, #0x14A2")),
    ("e1", K.asm("lde e1, #0x3E00")),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_%s" % (p, n), pw + w) for p, pw in (("none", []), ("real", mk523.W06A0001600040004)) for n, w in REGS]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows, 1):
            body = K.asm("x18.pset p6") + [K.NOP] + w + [K.NOP] * 3 + mk523.W00E0001808428066 + mk523.W06A0001600B40034
            K.write(out, name, mk463.kit(body + [K.NOP] + mk476.E1S9, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out524"))
