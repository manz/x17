"""Hundred-and-fortieth round: 00200017 50010003 ..'s and aba00017 0310a812 ..s back to back, for p1.

In a longer program p1 went 0 -> 1 across aba00017 0310a812 26000104 (1020 / 1365), which alone
(kit 139, registers and p as there) leaves p1 = 0.  Here the word before it, 00200017 50010003
a0000044 (s1 <- Y:[e2], R2 / e2 <- 0), runs first, from that program's state just before it:
s3 1, s4 4, s5 0x68, s7 1, s8 1, s13 8, s10 0x388A; e2 0x129E, e3 0x31, e4 1, e5 0x480; R2 0x12A6,
R3 0x31, R5 0xC00, R8 0x1451, R12 1; A1 0x68, A4 1, A7 0x31, A8 1, A12 0x480, A15 1; p3 p4 p6 p8
p9 p10 p12 p13 p14 set; Y:[0x129E] = V.  Slots 0 / 1 / 2 = p1, s1, s2.  Read 12 bytes.
  y5     V = 5 (as there)
  y0     V = 0
  only   V = 5, the second word replaced by nops

    python3 -I mk140.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W0020001750010003 = [0x00200017, 0x50010003, 0xA0000044]
WABA000170310A812 = [0xABA00017, 0x0310A812, 0x26000104]
S = {3: 1, 4: 4, 5: 0x68, 7: 1, 8: 1, 10: 0x388A}
E = {2: 0x129E, 3: 0x31, 4: 1, 5: 0x480}
R = {2: 0x12A6, 3: 0x31, 5: 0xC00, 8: 0x1451, 12: 1}
A = {1: 0x68, 4: 1, 7: 0x31, 8: 1, 12: 0x480, 15: 1}
P = (3, 4, 6, 8, 9, 10, 12, 13, 14)


def copy_p(k):
    return [0x9D82942E, 0x00240006 | k << 24, K.NOP]


def kit(v, second):
    w = K.seeds() + K.asm("ldi s9, #%#x" % v) + K.store(9, 0x129E) + [K.NOP]
    lines = ["lde e%d, #%#x" % (k, E.get(k, 0)) for k in range(1, 16)] + ["rimm R%d, #%#x" % (k, R.get(k, 0)) for k in range(1, 16)]
    lines += ["lda A%d, #%#x" % (k, A.get(k, 0)) for k in range(1, 16)]
    lines += K.p_all(0) + ["x18.pset p%d" % k for k in P]
    lines += ["ldi s%d, #%#x" % (k, S.get(k, 0)) for k in range(1, 16) if k != 13] + ["ldi s13, #8"]
    w += K.asm(*lines) + [K.NOP, K.NOP] + W0020001750010003 + (WABA000170310A812 if second else [K.NOP] * 3) + [K.NOP, K.NOP, K.NOP]
    return w + copy_p(1) + K.out_s(12, 0) + K.out_s(1, 1) + K.out_s(2, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, v, second) in enumerate((("y5", 5, True), ("y0", 0, True), ("only", 5, False)), 1):
            K.write(out, name, kit(v, second))
            f.write("%d %s one 12\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out140"))
