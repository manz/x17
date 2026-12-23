"""Five-hundred-and-forty-third round: 1c4295d8 00005009 .., 00000002 00000000 .. and 01766800 61cc0088 ..'s loads.

Kit 541: 1c4295d8 00005009 ..'s s2 and 00000002 00000000 ..'s s15 read the same value in both frames, so they may be loads
through A17 / A18, which kit 463 leaves unseeded (X:[0]'s leftovers); 01766800 61cc0088 ..'s s11 = 0x3008 is
frame A's own R8, and its B, p 1 row left the kit.  X:0x640 + 0x10 k + j <- 0x5000 + 0x100 k + j
(k 0 .. 4, j 0 .. 3), kit 463's frames, A<16 + k> <- 0x640 + 0x10 k, the word, the dump:
  0189, 0199: A / B, p 0 / 1.
  0215: A / B, p 0 / 1; 0215r: the same with R8 <- 0x77 first.
Read 292 bytes.  Wipe first.

    python3 -I mk543.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk459  # noqa: E402
import mk463  # noqa: E402
import mk541  # noqa: E402

W = dict(mk541.WORDS)
CELLS = [(0x640 + 0x10 * k + j, 0x5000 + 0x100 * k + j) for k in range(5) for j in range(4)]
SEED = K.asm(*["lda A%d, #%#x" % (16 + k, 0x640 + 0x10 * k) for k in range(5)]) + [K.NOP] * 2
R8 = K.asm("rimm R8, #0x77") + [K.NOP] * 2
WORDS = [("1c4295d800005009", SEED + W[0x1C4295D800005009]), ("000000020000000000001e00", SEED + W[0x000000020000000000001E00]), ("0176680061cc0088", SEED + W[0x0176680061CC0088]), ("0215r", SEED + R8 + W[0x0176680061CC0088])]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_%s_%d" % (n, f, p), mk459.plant(CELLS) + mk463.kit(w, f == "B", p))
            for n, w in WORDS for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out543"))
