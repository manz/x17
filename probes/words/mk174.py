"""Hundred-and-seventy-fourth round: which word on the 4400040d..81248eac leg moves A12 by 0x400 and clears A8.

On silicon (d255f04's route, first-arrival single reads) A12 reads 0x480 at 0x18E3, 0x880 at 00000003 09380020 ..
and 0x912, 0x480 at 0x914, 0x880 at 00000016 01181848 ..; A8 1 -> 0 between 01768800 00580098 .. and 00000016 01181848 ...  x17 moves neither.
Each file: seeds (A_k = 0x200 + 0x10 k, s / e / R distinct), then A12 <- 0x480, A8 <- 1, p as x17
has it at 80000010 30f87c05; the words with their slots; a nop sled long enough that a taken jump and the
fall-through meet; slots 0..14 = A1..A15.  Read 60 bytes.
  w8f9    4400040d ptst p1 + 0x8FA jmp mode 15 p1 +0xF, slots nops (sled to +0x14)
  w909    d005d8e6 lde.hi e4 #0x2EC7 + the 00000003 09380020 .. x03 6-syllable (940's rule reads a jump +0x24E;
          sled to +0x260)
  w912    64e5da6f 20000202 64e5da6f 20000202
  w914    the 01768800 00580098 .. 7-syllable (jumps +0x16), its delay bundles 00000017 77018000 .. x17.ms and 81248eac pcond
          (sled to +0x20)
x17: no A changes (A12 0x480, A8 1, the rest seeded).

    python3 -I mk174.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

PROG_P = (2, 3, 4, 6, 8, 9, 10, 12, 13, 14)
W4400040D = [0x4400040D, 0x45E001EB, K.NOP, K.NOP]
WD005D8E6 = [0xD005D8E6, 0x00000003, 0x09380020, 0x10000000, 0x20000000, 0x00000000, 0x0020C010]
W64E5DA6F20000202 = [0x64E5DA6F, 0x20000202]
W0176880000580098 = [0x01768800, 0x00580098, 0x28000000, 0x00042943, 0x9C10E060, 0x07000038, 0x00007004,
        0x00000017, 0x77018000, 0xA0000042, 0x81248EAC]
CASES = (("w4400040d", W4400040D, 0x14), ("wd005d8e6", WD005D8E6, 0x260), ("w64e5da6f20000202", W64E5DA6F20000202, 4), ("w0176880000580098", W0176880000580098, 0x20))


def kit(words, sled):
    pre = ["lda A12, #0x480", "lda A8, #1", *K.p_all(0), *["x18.pset p%d" % k for k in PROG_P]]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP]
    j = len(w)
    w += words
    w += [K.NOP] * (j + sled - len(w))
    for k in range(1, 16):
        w += K.out_a(k, k - 1)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, sled) in enumerate(CASES, 1):
            K.write(out, name, kit(words, sled))
            f.write("%d %s one 60\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out174"))
