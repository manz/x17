"""Two-hundred-and-seventy-ninth round: is 005001c3 00480008 ..'s jump taken on Y[e1] != 0?

Silicon leaves the band loop after pass 2 between 2cc5db2f 20000202 and 4405dae6, and reaches 4405dae6 with e4
0x2ED7 where x17 (5005dac6's e4 <- 0x2ED6) has 0x2ED6.  x17 always takes 005001c3 00480008 ..'s jump over 42e40227 ..
0xB7A; kit 275 saw it taken with e1 <- Y[0x2EC4] = 0x77.  In the program Y[0x2EC4] is 0 (x17).
Kit 275's layout (005001c3 00480008 .., 5005dac6, 4180028a; e1 0x2EC4), Y:0x2ED6 0x1234, 0x2ED7 0x2345, and
Y:0x2EC4 planted as below.  Kit 216's frame (OUT 0x140), p prog.  Read 276 bytes.
  lay_0     Y:0x2EC4 = 0
  lay_1     Y:0x2EC4 = 1
  lay_neg   Y:0x2EC4 = 0xFFFF

    python3 -I mk279.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk275  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = []
    for name, v in (("lay_0", 0), ("lay_1", 1), ("lay_neg", 0xFFFF)):
        mk275.PLANT = ((0x2EC4, v), (0x2ED6, 0x1234), (0x2ED7, 0x2345))
        files.append((name, mk275.planted(mk275.W005001C300480008 + mk275.W5005DAC6 + mk275.W4180028A, ("lde e1, #0x2ec4",))))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out279"))
