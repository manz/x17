"""Five-hundred-and-twenty-fifth round: how far before 00e00018 08428066 .. a store lets 06a00016 00b40034 .. jump.

Kits 523 / 524: 06a00016 00b40034 .. jumps only when a Y store (02c00058 00046562 .., or mk98's st Y:[e1]) sits exactly four
bundles before 00e00018 08428066 .. (three nops between); any other bundle there, or the store one or two
bundles earlier, keeps it from jumping.  Kit 523's frame (p6 set, <pre>, k nops, 00e00018 08428066 .., 06a00016 00b40034 ..,
kit 476's s9 <- e1 copy, kit 463's dump):
  <pre>_<k>: pre real (06a00016 00040004 .. + 0x136F), f (02c00058 00046562 .. alone), c (06a00016 00040004 .. alone), st (lde e1 #0x1094 and
  st Y:[e1] <- s9), ldi (ldi s9 #0x5A5); k = 0 .. 5.
A taken jump leaves the dump (9 halfwords unwritten, then registers).  Read 292 bytes.  Wipe first.

    python3 -I mk525.py [OUTDIR]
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

PRES = [
    ("real", mk523.W06A0001600040004),
    ("f", mk523.W06A0001600040004[3:]),
    ("c", mk523.W06A0001600040004[:3]),
    ("st", [0x44021286] + mk523.STORE),
    ("ldi", K.asm("ldi s9, #0x5A5")),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_%d" % (n, k), w + [K.NOP] * k) for n, w in PRES for k in range(6)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows, 1):
            body = K.asm("x18.pset p6") + [K.NOP] + w + mk523.W00E0001808428066 + mk523.W06A0001600B40034
            K.write(out, name, mk463.kit(body + [K.NOP] + mk476.E1S9, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out525"))
