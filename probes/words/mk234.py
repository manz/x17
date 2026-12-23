"""Two-hundred-and-thirty-fourth round: who writes e14 before 1142a817 b20ce19c ...

Kit 233: 1142a817 b20ce19c .. is e12 <- e14 + 1 (e14 0x10E0 -> e12 0x10E1); in the 84a00013 23ac6102 .. 00000019 00040000 .. sequence
e14 is 2 there (e12 3).  The single-word kits' "+ 1" (e12 0x123 -> 0x124, 0 -> 1) says e14 held
e12's value in those frames, which set e12 with lde: does lde e12 write e14 too?  No readout has
shown e14: each file copies it into e1 (rop e1 <- e14, 402003c7, slot 0) at the end, before kit
228's own e11 <- e12.  Kit 228's frame (program state) unless noted.  Read 276 bytes.
  lde_e12      lde e12, #0x55 only
  cut_1769     84a00013 23ac6102 .. 18176ef0 41860000
  cut_176b     84a00013 23ac6102 .. 00200014 b2e40f02
  cut_176e     84a00013 23ac6102 .. 40054e0f a25e0961
  cut_1773     84a00013 23ac6102 .. 00000019 00040000 ..

    python3 -I mk234.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import W026003F74283CA00  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk220 import W84A0001323AC6102, WA0142E1040140274, W18176EF041860000, W00200014B2E40F02, W402014E7, W40054E0FA25E0961  # noqa: E402
from mk228 import frame as frame228  # noqa: E402

E1_E14 = 0x402003C7


def main(out):
    os.makedirs(out, exist_ok=True)
    to_1769 = W84A0001323AC6102 + WA0142E1040140274 + W18176EF041860000
    to_176b = to_1769 + W00200014B2E40F02
    to_176e = to_176b + W402014E7 + W40054E0FA25E0961
    to_1773 = to_176e + W026003F74283CA00 + dict(WORDS)["w0000001900040000"]
    files = (
        ("lde_e12", K.asm("lde e12, #0x55") + [K.NOP, K.NOP]),
        ("cut_1769", to_1769), ("cut_176b", to_176b), ("cut_176e", to_176e), ("cut_1773", to_1773),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, frame228(words + [K.NOP, E1_E14]))
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out234"))
