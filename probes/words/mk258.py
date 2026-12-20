"""Two-hundred-and-fifty-eighth round: AAC 0xB24 (does it branch? s6?) and 0xB30.

A fingerprint stub at 0xB2D never fired in packet 0 while one at 0xB24 did, and x17's generic
decode of 0xB24 (1c007ff6 10870606 4c000140) negates s6 (0x1F -> 0xFFFFE1).  x17 now also runs
0xB2D (1455) and stops at 0xB30's 1d0330e3 00000018 b0008000 8a800000 00004002 00310010.  Kit
216's frame (seeds, R zeroed, the word, fifteen R markers, OUT 0x100): R1 .. R15 read one high
where a marker ran; markers skipped show a jump.  Read 276 bytes.
  b24_prog b24_p0 b24_p1   0xB24, p prog / all clear / all set
  b24_s6                   0xB24, p prog, s6 0x1F, e1 0x2A70, e3 0x1F
  b30_prog b30_p0 b30_p1   0xB30, p prog / all clear / all set

    python3 -I mk258.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import ALL_P  # noqa: E402

B24 = [0x1C007FF6, 0x10870606, 0x4C000140]
B30 = [0x1D0330E3, 0x00000018, 0xB0008000, 0x8A800000, 0x00004002, 0x00310010]


def main(out):
    os.makedirs(out, exist_ok=True)
    files = []
    for name, w in (("b24", B24), ("b30", B30)):
        files += [(name + "_prog", frame(w)), (name + "_p0", frame(w, ps=())),
                  (name + "_p1", frame(w, ps=ALL_P))]
        if name == "b24":
            files.append(("b24_s6", frame(w, over=("ldi s6, #0x1f", "lde e1, #0x2a70", "lde e3, #0x1f"))))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out258"))
