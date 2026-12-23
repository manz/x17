"""Two-hundred-and-seventy-third round: 80980dac (pcond) and 5040018b (jmp).

Silicon at 4405d8c6 has s6 0x25 (300000f6 17065380 ..'s) and p4 0, where x17 runs 80980dac's p4 <- 1, falls through
5040018b and runs fffff9c2 00000007 .. to 4d8000eb (s6 <- 0xFFFF).  A taken 5040018b fits both.  Kit 216's frame; the
words, then the fifteen R markers: skipped markers measure a jump.  Read 276 bytes.
  b44_prog b44_p0 b44_p1    80980dac alone
  b44_e                     80980dac, x17's state at 80980dac: s6 0x25, R6 0xFFE4, e8 9, A12 0x87F, p as x17's
                            (p0, p3, p5, p6, p8, p10, p12 .. p14)
  b45_prog b45_p0 b45_p1    5040018b alone (its two slots are markers R1, R2)
  pair_e                    80980dac, 5040018b, the b44_e state

    python3 -I mk273.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import ALL_P  # noqa: E402

W80980DAC = [0x80980DAC]
W5040018B01 = [0x5040018B]
PS = (3, 5, 6, 8, 10, 12, 13, 14)
ST = ("ldi s6, #0x25", "rimm R6, #0xffe4", "lde e8, #9", "lda A12, #0x87f")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = []
    for name, w in (("80980dac", W80980DAC), ("5040018b01", W5040018B01)):
        files += [(name + "_prog", frame(w)), (name + "_p0", frame(w, ps=())), (name + "_p1", frame(w, ps=ALL_P))]
        if name == "80980dac":
            files.append(("80980dac_e", frame(w, ps=PS, over=ST)))
    files.append(("pair_e", frame(W80980DAC + W5040018B01, ps=PS, over=ST)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out273"))
