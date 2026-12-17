"""Fifteenth round: does the sequence q 0x206f..0x2088 really end in the k = 1 stop on silicon?

Every row on the path to it is measured (rli R4 = 1, 878's p10 <- R4 == 0, 881's ctl 2 on p10, the
call to 0x206f, 1249's p1 <- 1), so x17 ends at the x17sty stop form with k = 1 on p1 (648, 667,
782).  These files run the eleven bundles straight from the register state the program has at
0x206f, then mark and halt.
  seq      Y:0x700 = 0x111; state; the 11 bundles; then slot 0 = 0x222, slot 1 = s1, slot 2 = p1,
           slot 3 = A1, halt.  x17: the stop, slot 0 stays 0x111 (+0xA98 0x04C00202).
  seq_nos  the same without the last bundle (the stop): the control, which should complete.
  seq_p0   the stop bundle alone right after clearing p1 (state as seq): 648's k = 1 on p1 clear.
Read 16 bytes.

    python3 -I mk15.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

SEQ = [
    [0x40229066],
    [0x0085D039, 0x42142000, 0x01C20020, 0x00000000],
    [0x9C85D055, 0x20838C00],
    [0x428215AF, 0x20838202],
    [0x4405D006],
    [0x2000008F, 0x20838000],
    [0x40229046],
    [0x4202900F, 0xA2500000],
    [0x4202902F, 0xA4500000],
    [0xFFFFF802, 0x60000007, 0x00002000, 0x80800000, 0x00024808, 0x00000E00],
]
STOP = [0x00000017, 0x20010109, 0x60003800]
S = {3: 4, 4: 4, 5: 0x5154, 8: 1}
E = {1: 0x108E, 2: 0x11C0, 5: 2, 9: 3}
R = {4: 1, 6: 4}
A = {11: 3, 15: 0x14AA, 16: 0x14AB, 17: 0x11C3, 18: 0x11C4}
P1 = (7, 10, 12, 13)


def state():
    lines = ["ldi s%d, #%d" % (k, S.get(k, 0)) for k in range(1, 16)]
    lines += ["lda A%d, #%#x" % (k, A.get(k, 0)) for k in range(1, 19)]
    lines += ["rimm R%d, #%#x" % (k, R.get(k, 0)) for k in range(1, 16)]
    lines += ["lde e%d, #%#x" % (k, E.get(k, 0)) for k in range(2, 16)]
    lines += ["x18.pset p%d" % k if k in P1 else "x18.pclr p%d" % k for k in range(1, 16)]
    w = K.asm(*lines)
    return w + K.asm("lde e1, #%#x" % E[1]) + [K.NOP, K.NOP]


def file(seq, stop, p1_clear=False):
    w = K.asm("ldi s10, #0x111") + K.store(10, K.YOUT) + [K.NOP] + state()
    if p1_clear:
        w += K.asm("x18.pclr p1") + [K.NOP]
    for b in seq:
        w += b
    w += stop + [K.NOP, K.NOP]
    w += K.asm("ldi s10, #0x222") + K.store(10, K.YOUT) + [K.NOP]
    return w + K.out_s(1, 1) + K.out_p(1, 2) + K.out_a(1, 3)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (("seq", file(SEQ, STOP)), ("seq_nos", file(SEQ, [])), ("seq_p0", file([], STOP, True)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out15"))
