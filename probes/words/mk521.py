"""Five-hundred-and-twenty-first round: which word writes X:0x14A2 / 0x14A4.

mk94 / mk95: silicon's X:0x14A2 is 0 at 00000062 00000040 ..'s place and 1 at 80029619 e0040006 ..'s (X:0x14A4's 1 needs
00000062 00000040 ..), so a word of 00000062 00000040 .. to 06a00016 00040004 .. or 2d25d9cf 20000202 .. 41bf928a writes them; 02e00016 02185560 .. / 02e00016 02145560 .. are long
ENDs, so the kit's full dump would not run after them.  Kit 463's seeds, X / Y plants and p,
X:0x14A2 / 0x14A4 <- 0x33 / 0x34, the word, three nops, then Y:0x700 / 0x701 <- X:0x14A2 /
0x14A4 (dld through A13, 12 syllables, inside a long END's budget) and a halt:
  <q>_<f>_<p>: cells 0 / 1 are the two X cells; the rest of the read stays as wiped.
Read 292 bytes.  Wipe first.

    python3 -I mk521.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import census as C  # noqa: E402
import mk459  # noqa: E402
import mk461  # noqa: E402
import mk463  # noqa: E402

WORDS = [
    (0x0000006200000040, [0x00000062, 0x00000040, 0x00180000, 0x0200000C, 0x1C08283A, 0x80024AA0]),
    (0x0000003616664000, [0x00000036, 0x16664000, 0x6A00202C]),
    (0x06C0005600856000, [0x06C00056, 0x00856000, 0xEC350085]),
    (0x02E0001602185560, [0x02E00016, 0x02185560, 0xEE28AC60]),
    (0x06A0001600040004, [0x06A00016, 0x00040004, 0x8A000105]),
    (0x02C0005800046562, [0x02C00058, 0x00046562, 0x00670005, 0xE2023000]),
    (0x00E0001808428066, [0x00E00018, 0x08428066, 0x0002A451, 0x02060000]),
    (0x06A0001600B40034, [0x06A00016, 0x00B40034, 0x8BFFF105]),
    (0x02E0001602145560, [0x02E00016, 0x02145560, 0xEE2DAC65]),
    (0x2D25D9CF20000202, [0x2D25D9CF, 0x20000202]),
    (0x42400628, [0x42400628]),
    (0x44029EE6, [0x44029EE6]),
    (0x5005D9C6, [0x5005D9C6]),
]
XCELLS = ((0x14A2, 0x33), (0x14A4, 0x34))


def readout():
    w = []
    for i, (a, _) in enumerate(XCELLS):
        w += K.asm("lda A13, #%#x" % a) + [K.NOP] + K.asm("dld s9, A13, s0, e0", "lde e1, #%#x" % (0x700 + i))
        w += [0x2007C00F, 0x21238000]  # Y:[e1] <- s9
    return w


def kit(word, shift, p):
    w = mk463.xplants(shift) + mk459.plant(list(XCELLS)) + mk461.plant(shift) + C.seeds(shift)
    w += K.asm(*K.p_all(p)) + [K.NOP] + list(word) + [K.NOP] * 3 + readout()
    return w + K.asm("x17.halt") * 0x40


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, f, p), w, f == "B", p) for q, w in WORDS for f, p in (("A", 0), ("A", 1), ("B", 0))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, kit(w, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out521"))
