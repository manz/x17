"""Five-hundred-and-third round: is 06a00016 00b40034 ..'s p6 jump relative or absolute?

Kit 502: with p6 alone 06a00016 00b40034 .. leaves and the dump resumes 11 halfwords in, with registers that are
not the kit's; with p all 1 no sled caught it.  Kit 502's p6 row with N nops before the word: a
relative target moves its landing with N, an absolute one does not.
  pad<N>: N = 0, 1, 2, 3, 6, 16, 64.
Read 292 bytes.  Wipe first.

    python3 -I mk503.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

W06A0001600B40034 = [0x06A00016, 0x00B40034, 0x8BFFF105]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, n in enumerate((0, 1, 2, 3, 6, 16, 64), 1):
            pre = K.asm("x18.pset p6") + [K.NOP] * n
            K.write(out, "pad%d" % n, mk463.kit(pre + W06A0001600B40034 + [K.NOP] + mk476.E1S9, False, 0))
            f.write("%d pad%d one 292\n" % (i, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out503"))
