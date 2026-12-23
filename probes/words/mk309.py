"""Three-hundred-and-ninth round: does 0d5001c3 00240040 .. set p8?

Kits 307 / 308: 618000eb and 6040d9eb jump when p8 is clear.  Silicon comes back to
00000000 204c0008 .. in packet 0, which fits 6040d9eb jumping on its second visit, but x17 has p8 1 there, set by
0d5001c3 00240040 .. (0d5001c3 00240040 18190000 00000000 00000000 80008030, 1325's p2 jump word; its p8 write is
x17's generic w2[16:13] rule).  The word alone in kit 216's frame, p8 clear before it (p2 clear,
so 1325's jump stays off).  Read 276 bytes: p8 in the readout.
  e8_2ebf    e8 0x2EBF (both x17 visits)
  e8_0       e8 0
  p_none     e8 0x2EBF, p all clear
  ctrl       no word, e8 0x2EBF

    python3 -I mk309.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk285 import PP  # noqa: E402

W0D5001C300240040 = [0x0D5001C3, 0x00240040, 0x18190000, 0x00000000, 0x00000000, 0x80008030]
PS = tuple(k for k in PP if k not in (2, 8))


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("e8_2ebf", frame(W0D5001C300240040, ps=PS, over=("lde e8, #0x2ebf",))),
        ("e8_0", frame(W0D5001C300240040, ps=PS, over=("lde e8, #0",))),
        ("p_none", frame(W0D5001C300240040, ps=(), over=("lde e8, #0x2ebf",))),
        ("ctrl", frame([], ps=PS, over=("lde e8, #0x2ebf",))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out309"))
