"""Five-hundredth round: how long 02e00016 02185560 ..'s and 082294f4 92026100's stops let the program run.

Kits 497, 498: alone, 082294f4 92026100's bundle (92026100 0005da4f ae700021 40400688) and 02e00016 02185560 ..
(02e00016 02185560 ee28ac60, w1 as 8021a016 02185000 ..'s END) stop the dump 1.5 cells in.  Kit 477's sled
after each: s14 <- 0x5A5A, the word, a nop (_o1), then markers Y:[0x700 + i] <- s14; the written
cells count the bundles that ran.  1492 repeats kit 477's rows as the reference (9 / 8 cells).
Read 292 bytes.  Wipe first.

    python3 -I mk500.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk477  # noqa: E402

WORDS = [
    ("130e", [0x92026100, 0x0005DA4F, 0xAE700021, 0x40400688]),
    ("02e0001602185560", [0x02E00016, 0x02185560, 0xEE28AC60]),
    ("8021a01602185000", [0x8021A016, 0x02185000, 0xE02AA700]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_o%d" % (t, pad), mk477.kit(w, pad)) for t, w in WORDS for pad in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out500"))
