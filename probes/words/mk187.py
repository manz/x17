"""Hundred-and-eighty-seventh round: 0c054e17 18069200 .. and 0000f800 01800018 .. alone, and 0xA13 -> 0xA22 in sequence (1404's count).

Silicon in the program: 0c054e17 18069200 80540300 also sets A6 1 -> 0x480; 0000f800 01800018 ..
leaves e3 / R3 0x480 and e5 0 (x17: 0x1F, 0x1F, kept); and 990281e3 a0000119 ..'s loop ran 0x3FE steps where its
lone rule (max(e4, 1) + 1 from e4 0x3FB) gives 0x3FC.
  a13_full, a13_p0   0c054e17 18069200 .. alone, kit 177's frame (12 nops, 69-slot readout), p prog / all 0.  276 B.
  a32_lad            0000f800 01800018 .. alone in kit 178's ladder, p prog.  20 bytes.
  a32_full           0000f800 01800018 .. alone, 69-slot readout behind a 0x70-nop sled, p prog.  276 bytes.
  seq20, seq10       0c054e17 18069200 .., 00000003 00300120 .., 190281e3 00180118 .., 990281e3 a0000119 .. back to back from e4 = 0x20 / 0x10 (the program's
                     50007fc6 loads 0x3FE), p prog.
  seq_no13           00000003 00300120 .., 190281e3 00180118 .., 990281e3 a0000119 .. from e3 0x2A70, e4 0x1F (x17's state after 0c054e17 18069200 .. from
                     e4 0x20), p prog.
  seq*: Y:[0x2A70 + i] = 0x1100 + i (i < 0x40) written first; A6 0x260, s5 0x555, s6 0x666; slots
  s5, s6, e3, e4, A6, p9.  24 bytes.
prog: x17's p at 0c054e17 18069200 .. (p0..p4, p6, p8, p10, p12..p14).

    python3 -I mk187.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk177 import readout  # noqa: E402

W_0C054E1718069200 = [0x0C054E17, 0x18069200, 0x80540300]
W_0000000300300120 = [0x00000003, 0x00300120, 0x78012000, 0x9A000000, 0x00004831, 0x30324000]
W_190281E300180118 = [0x190281E3, 0x00180118, 0x18012000, 0x21800000, 0x00004832, 0x30324000]
W_990281E3A0000119 = [0x990281E3, 0xA0000119, 0x180D2000, 0x1A000006, 0x00004832, 0x303E4000]
W_0000F80001800018 = [0x0000F800, 0x01800018, 0x00000000, 0x00000003, 0x40100060, 0x00000010, 0x0000700C]
PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)


def p_lines(p, ps):
    return [*K.p_all(p), *["x18.pset p%d" % k for k in ps]]


def full(word, p, ps, sled=12):
    return K.seeds() + K.asm(*p_lines(p, ps)) + [K.NOP, K.NOP] + word + [K.NOP] * sled + readout()


def seq(words, over):
    w = K.seeds()
    for i in range(0x40):
        w += K.asm(*K.load24(11, 0x1100 + i)) + [K.NOP] + K.store(11, 0x2A70 + i) + [K.NOP]
    pre = ["lda A6, #0x260", "ldi s5, #0x555", "ldi s6, #0x666", *over, *p_lines(0, PROG_P)]
    w += K.asm(*pre) + [K.NOP] * 8
    for word in words:
        w += word
    w += [K.NOP] * 12
    return w + K.out_s(5, 0) + K.out_s(6, 1) + K.out_e(3, 2) + K.out_e(4, 3) + K.out_a(6, 4) + K.out_p(9, 5)


def main(out):
    os.makedirs(out, exist_ok=True)
    mk180.WORD = W_0000F80001800018  # mk180.lad reads its module's WORD
    files = (
        ("0c054e1718069200_full", full(W_0C054E1718069200, 0, PROG_P), 276),
        ("0c054e1718069200_p0", full(W_0C054E1718069200, 0, ()), 276),
        ("0000f80001800018_lad", mk180.lad(0, PROG_P), 20),
        ("0000f80001800018_full", full(W_0000F80001800018, 0, PROG_P, 0x70), 276),
        ("seq20", seq((W_0C054E1718069200, W_0000000300300120, W_190281E300180118, W_990281E3A0000119), ("lde e4, #0x20",)), 24),
        ("seq10", seq((W_0C054E1718069200, W_0000000300300120, W_190281E300180118, W_990281E3A0000119), ("lde e4, #0x10",)), 24),
        ("seq_no13", seq((W_0000000300300120, W_190281E300180118, W_990281E3A0000119), ("lde e3, #0x2a70", "lde e4, #0x1f")), 24),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out187"))
