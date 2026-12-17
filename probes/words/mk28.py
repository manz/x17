"""Twenty-eighth round: more points for an x19's s9 result.

mk20: 30003019 9a205505 48683602 8e000000 wrote s10 <- s10 << 2 and e10 <- R6 + 6 under two seed
sets, and s9 0x923 -> 0xFFFF7F, 0xFFFDD9 -> 0xFFFF91, which no rule fits from two points.  Here
mk.py's regs files under seed sets 2 and 3 (pseudo-random 16-bit registers), p all 0 and all 1.
  w1c7_rJ_pP   312 bytes

    python3 -I mk28.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk", os.path.join(HERE, "mk.py"))
MK = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(MK)

W1C7 = [0x30003019, 0x9A205505, 0x48683602, 0x8E000000]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for j, p in ((2, 0), (3, 0), (2, 1)):
            i += 1
            name = "w1c7_r%d_p%d" % (j, p)
            K.write(out, name, MK.regs("w1c7", W1C7, j, p, i))
            f.write("%d %s one 312\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out28"))
