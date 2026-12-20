"""Two-hundred-and-thirty-fourth round: who writes e14 before 0x1777.

Kit 233: 0x1777 is e12 <- e14 + 1 (e14 0x10E0 -> e12 0x10E1); in the 0x1765 .. 0x1773 sequence
e14 is 2 there (e12 3).  The single-word kits' "+ 1" (e12 0x123 -> 0x124, 0 -> 1) says e14 held
e12's value in those frames, which set e12 with lde: does lde e12 write e14 too?  No readout has
shown e14: each file copies it into e1 (rop e1 <- e14, 402003c7, slot 0) at the end, before kit
228's own e11 <- e12.  Kit 228's frame (program state) unless noted.  Read 276 bytes.
  lde_e12      lde e12, #0x55 only
  cut_1769     0x1765 .. 0x1769
  cut_176b     0x1765 .. 0x176B
  cut_176e     0x1765 .. 0x176E
  cut_1773     0x1765 .. 0x1773

    python3 -I mk234.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import W1770  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk220 import W1765, W1767, W1769, W176B, W176D, W176E  # noqa: E402
from mk228 import frame as frame228  # noqa: E402

E1_E14 = 0x402003C7


def main(out):
    os.makedirs(out, exist_ok=True)
    to_1769 = W1765 + W1767 + W1769
    to_176b = to_1769 + W176B
    to_176e = to_176b + W176D + W176E
    to_1773 = to_176e + W1770 + dict(WORDS)["w1773"]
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
