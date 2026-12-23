"""Hundred-and-eighty-ninth round: where 0000f800 01800018 ..'s e3 comes from, and the one extra step of 990281e3 a0000119 ..'s loop
in the program.

Kit 188: 0e019014 82600703 does R3 <- e3, so e3 is 0x480 there in the program, but kit 187 read 0000f800 01800018 ..'s e3 as
0.  The program reaches 0000f800 01800018 .. with e3 0x2EC7 (4c05d8e6's lde), so e3 <- Y:[e3] fits both.
  a32_ye3    e3 0x2EC7, Y:[0x2EC7] = 0x4321, Y:[0x1030] = 0x5555; 0000f800 01800018 .. alone, 69-slot readout behind a
             0x70-nop sled, p prog.  276 bytes.
  a32_y1030  e3 seed 0x1030, Y:[0x1030] = 0x5555, Y:[0x2EC7] = 0x4321; same frame.  276 bytes.
Loop (kit 188: E steps from e4 E entering 00000003 00300120 ..; the program ran 0x3FE from 0x3FD):
  big_no13   00000003 00300120 .., 190281e3 00180118 .., 990281e3 a0000119 .. from e3 0x2A70, e4 0x3FD.
  prog_a12   50007fc6's lde e4 #0x3FE (50007fc6), 0c054e17 18069200 .., 00000003 00300120 .., 190281e3 00180118 .., 990281e3 a0000119 .. back to back, A12 0x480.
  mid_a12    the same from lde e4 #0x20 (kit 187's seq20, but with no nops before 0c054e17 18069200 ..).
  All: A6 0x260, s5 0x555, s6 0x666, p prog; slots s5, s6, e3, e4, A6, p9.  24 bytes.
prog: x17's p at 0c054e17 18069200 .. (p0..p4, p6, p8, p10, p12..p14).

    python3 -I mk189.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk177 import readout  # noqa: E402
from mk187 import PROG_P, W_0C054E1718069200, W_0000000300300120, W_190281E300180118, W_990281E3A0000119, W_0000F80001800018, p_lines  # noqa: E402


def put_y(addr, v):
    return K.asm(*K.load24(11, v)) + [K.NOP] + K.store(11, addr) + [K.NOP]


def a32(over):
    w = K.seeds() + put_y(0x2EC7, 0x4321) + put_y(0x1030, 0x5555)
    w += K.asm(*over, *p_lines(0, PROG_P)) + [K.NOP, K.NOP]
    return w + W_0000F80001800018 + [K.NOP] * 0x70 + readout()


def loop(over, words):
    pre = ["lda A6, #0x260", "ldi s5, #0x555", "ldi s6, #0x666", *over, *p_lines(0, PROG_P)]
    w = K.seeds() + K.asm(*pre) + [K.NOP] * 8
    for word in words:
        w += word
    w += [K.NOP] * 12
    return w + K.out_s(5, 0) + K.out_s(6, 1) + K.out_e(3, 2) + K.out_e(4, 3) + K.out_a(6, 4) + K.out_p(9, 5)


def main(out):
    os.makedirs(out, exist_ok=True)
    tail = (W_0C054E1718069200, W_0000000300300120, W_190281E300180118, W_990281E3A0000119)
    files = (
        ("0000f80001800018_ye3", a32(("lde e3, #0x2ec7",)), 276),
        ("0000f80001800018_y1030", a32(()), 276),
        ("big_no13", loop(("lde e3, #0x2a70", "lde e4, #0x3fd"), (W_0000000300300120, W_190281E300180118, W_990281E3A0000119)), 24),
        ("prog_a12", loop(("lda A12, #0x480",), ([0x50007FC6],) + tail), 24),
        ("mid_a12", loop(("lda A12, #0x480",), ([0x50000406],) + tail), 24),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out189"))
