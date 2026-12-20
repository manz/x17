"""Three-hundred-and-thirtieth round: AAC 0xC15's p3, and kit 329's p writers on other seeds.

Kit 329: alone, 0xBEB sets p8 from all clear, 0xBF3 clears p7 from all set, 0xC02 sets p7 from
all clear, 0xC08 moves no p.  Silicon reaches 0xC08 with p3 0, p8 1 and takes 0xC15 (br on p3);
the words between are 0xC0A (31166670 46160000), 0xC0C (882151c1 .., 7 syllables) and 0xC13
(e0f42670 42160030).
  w_Q_S     word Q alone after the preset S: 0 p all clear, 1 p all set, 7 / 8 p7 / p8 alone,
            78 p7 and p8, 3 p3 alone.
  z_Q_S     the same with the seeds' s / e / A / R all 0 (shifted seeds), for Q in 0xBEB,
            0xBF3, 0xC02 and the three above, S 0 and 1.
Out p3, p7, p8, p12 (slots 0 .. 3).  A word that jumps away leaves no readout (time out).
Read 16 bytes.

    python3 -I mk330.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORDS = {
    0xBEB: [0x18000019, 0x00045000, 0x00000008, 0x27A00000],
    0xBF3: [0x00001802, 0x00000000, 0x06C2E000, 0x18100000, 0x0000F028, 0x00841000],
    0xC02: [0x00000003, 0x00000000, 0x0798E000, 0x1860000C, 0x0002C000, 0x00200120],
    0xC0A: [0x31166670, 0x46160000],
    0xC0C: [0x882151C1, 0x00000541, 0x0380C0C0, 0x40000000, 0x00000060, 0x00001800, 0x00000000],
    0xC13: [0xE0F42670, 0x42160030],
}
PRESETS = {"0": (), "1": tuple(range(1, 16)), "7": (7,), "8": (8,), "78": (7, 8), "3": (3,)}


def zero_seeds():
    lines = []
    for k in range(1, 16):
        lines += ["ldi s%d, #0" % k, "lde e%d, #0" % k, "lda A%d, #0" % k, "rimm R%d, #0" % k]
    return K.asm(*lines)


def kit(q, preset, zero):
    w = (zero_seeds() if zero else K.seeds()) + K.asm(*K.p_all(0))
    ps = PRESETS[preset]
    if ps:
        w += K.asm(*("x18.pset p%d" % k for k in ps))
    w += [K.NOP] + WORDS[q] + [K.NOP] * 3
    return w + K.out_p(3, 0) + K.out_p(7, 1) + K.out_p(8, 2) + K.out_p(12, 3) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("w_%x_%s" % (q, s), kit(q, s, False)) for q in (0xC0A, 0xC0C, 0xC13) for s in PRESETS]
    files += [("z_%x_%s" % (q, s), kit(q, s, True)) for q in WORDS for s in ("0", "1")]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out330"))
