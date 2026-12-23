"""Five-hundred-and-twenty-second round: what 00e00018 08428066 ..'s p6 <- 1 depends on.

mk98: with 06a00016 00040004 .. + 0x136F replaced by ldi s9 #0x5A5 / lde e1 #0x1094 / st Y:[e1] <- s9, 06a00016 00b40034 ..'s
jump is not taken; replaced by mk94's X readout (lda / dld / lde / st) it is.  Kit 501 had 00e00018 08428066 ..
set p6 in both p.  Kit 463's frames, p all 0 / 1, a prefix, three nops, 00e00018 08428066 .., kit 476's s9 <- e1
copy, then kit 463's dump:
  <prefix>_<f>_<p>: none, s9 0 / 0x5A5 / 0x7FFFFF / 0x800000 (ldi), e1 0x3E00 (lde), mark (mk98's
  marker syllables), rd (mk98's readout syllables).
Read 292 bytes.  Wipe first.

    python3 -I mk522.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

W00E0001808428066 = [0x00E00018, 0x08428066, 0x0002A451, 0x02060000]
STORE = [0x2007C00F, 0x21238000]
PREFIXES = [
    ("none", []),
    ("s9z", K.asm("ldi s9, #0")),
    ("s9m", K.asm("ldi s9, #0x5A5")),
    ("s9p", K.asm(*K.load24(9, 0x7FFFFF))),
    ("s9n", K.asm(*K.load24(9, 0x800000))),
    ("e1", K.asm("lde e1, #0x3E00")),
    ("mark", [0xCB20B4AB, 0x44021286] + STORE),
    ("rd", [0x41A29446, K.NOP, 0x4256A009, 0x44021266] + STORE),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_%s_%d" % (n, f, p), w, f == "B", p) for n, w in PREFIXES for f, p in (("A", 0), ("A", 1), ("B", 0))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w + [K.NOP] * 3 + W00E0001808428066 + [K.NOP] + mk476.E1S9, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out522"))
