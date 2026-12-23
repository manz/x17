"""Three-hundred-and-sixty-ninth round: a run of words, for the p3 0c01b808 branches on.

Silicon's packet 0 has p3 = 1 at 0c01b808 and takes its br p3 past 58027926's lde e6; x17 has p3 = 0
(9c0278b5 26e5ba41 clears it, nothing sets it again).  census.py's _a frame (73 slots, mark last), gen.py (A)
and shifted (B) seeds, p all P.  PRED.txt alongside holds x17's rows.
  QQQQ_S_P  word at 0xQQQQ, seeds S, p all P.
Read 292 bytes.  Wipe first.

    python3 -I mk369.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = [
    (0x9C0278B526E5BA41, [0x9C0278B5, 0x26E5BA41]),
    (0x00E00014B26D4703, [0x00E00014, 0xB26D4703]),
    (0x0000180200000000, [0x00001802, 0x00000000, 0x06C2E000, 0x18100000, 0x0000F028, 0x00841000]),
    (0xA4054D8F30006C00, [0xA4054D8F, 0x30006C00]),
    (0x00A729C000000018, [0x00A729C0, 0x00000018, 0xB380C100, 0x00C00000, 0x3C100000, 0x06000000, 0x00000000]),
    (0x00000003000000000798E000, [0x00000003, 0x00000000, 0x0798E000, 0x1860000C, 0x0002C000, 0x00200120]),
    (0x9C029C9530004219, [0x9C029C95, 0x30004219]),
    (0x3116667046160000, [0x31166670, 0x46160000]),
    (0x882151C100000541, [0x882151C1, 0x00000541, 0x0380C0C0, 0x40000000, 0x00000060, 0x00001800, 0x00000000]),
    (0xE0F4267042160030, [0xE0F42670, 0x42160030]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, word in WORDS:
            for shift, tag in ((False, "A"), (True, "B")):
                for p in (0, 1):
                    i += 1
                    words, _ = C.kit(word, shift, p, "a")
                    name = "%04x_%s_%d" % (q, tag, p)
                    K.write(out, name, words)
                    f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out369"))
