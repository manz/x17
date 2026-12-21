"""Four-hundred-and-first round: AAC 0xE0F's e13 <- 0x400.

ck32: e13 is 0 at 0xDF6 on pass 47 (x17 matched) and 0x400 entering 0xE13 on the loop's first
exit; of the words between, x17 has no e13 writer.  0xE0F (x19 0a000019 081c0068 00000200
75600000) is the suspect: its w2 = 0x200 is 0x400 >> 1.  Alone, from gen.py seeds (e13 = 0x10D0)
or shifted ones, and with fields moved.  census.py's _a frame, p all 0.
  e0f_A / e0f_B            the word, gen.py / shifted seeds.
  e0f_z                    gen.py seeds, e13 = R13 = 0 first.
  w2_100 / w2_600          w2 = 0x100 / 0x600.
  w1_x                     w1[31:24] 0x08 -> 0x00.
Read 292 bytes.  Wipe first.

    python3 -I mk401.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

E0F = [0x0A000019, 0x081C0068, 0x00000200, 0x75600000]


def kit(words, shift=False, pre=()):
    w = C.seeds(shift) + K.asm(*pre) + [K.NOP] + list(words) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [
        ("e0f_A", kit(E0F)),
        ("e0f_B", kit(E0F, True)),
        ("e0f_z", kit(E0F, pre=("lde e13, #0", "rimm R13, #0"))),
        ("w2_100", kit([E0F[0], E0F[1], 0x100, E0F[3]])),
        ("w2_600", kit([E0F[0], E0F[1], 0x600, E0F[3]])),
        ("w1_x", kit([E0F[0], E0F[1] & 0x00FFFFFF, E0F[2], E0F[3]])),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out401"))
