"""Two-hundred-and-fifty-first round: AAC 0xB27.

x17 now runs packet 0 through the band fill and 0xB0E .. 0xB24 and stops at 0xB27's 00000122
00000108 40000000 08300000 18182838 80004a0c (six syllables).  Kit 216's frame (seeds, R zeroed,
the word, fifteen R markers, OUT 0x100): R1 .. R15 read one high where a marker ran.
Read 276 bytes.
  b27_prog    p prog
  b27_p0      p all clear
  b27_p1      p all set
  b27_e       p prog; e1 0x2A70, e2 0x2A70, e3 0x1F, e8 0x2E70, e9 0x3FD, s6 0x1F, s7 0x1F (the
              program's state at 0xB24)

    python3 -I mk251.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402

B27 = [0x00000122, 0x00000108, 0x40000000, 0x08300000, 0x18182838, 0x80004A0C]
ALL_P = tuple(range(1, 16))
B24_STATE = ("lde e1, #0x2a70", "lde e2, #0x2a70", "lde e3, #0x1f", "lde e8, #0x2e70",
             "lde e9, #0x3fd", "ldi s6, #0x1f", "ldi s7, #0x1f")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("b27_prog", frame(B27)),
        ("b27_p0", frame(B27, ps=())),
        ("b27_p1", frame(B27, ps=ALL_P)),
        ("b27_e", frame(B27, over=B24_STATE)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out251"))
