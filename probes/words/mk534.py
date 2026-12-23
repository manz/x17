"""Five-hundred-and-thirty-fourth round: which of 06a00016 00b40034 .. / 02e00016 02145560 .. / 06a00016 00040004 .. clears Y:0x2EC2?

mk104 .. mk107: silicon's Y:0x2EC2 is 2 after 00e00018 08428066 .. and 0 at the 06a00016 00b40034 .. jump's landing (44029ee6);
with 06a00016 00b40034 .. .. 0x137F replaced it stays 2.  Route state at 06a00016 00b40034 .. (x17's, below), Y:0x2EC0 ..
0x2EC4 <- 0x70 .. 0x74, p as the route's but p6 clear (no jump), the word(s), three nops, then
Y:0x700 / 0x701 <- Y:0x2EC2 / 0x2EC3 (10 syllables, inside 02e00016 02145560 ..'s long END budget) and a halt:
  none, 1377, 137a, 137d, all (the three in order).
Read 292 bytes; cells 0 / 1.  Wipe first.

    python3 -I mk534.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402

S = {2: 0x7FFF00, 5: 0x80, 6: 2, 8: 1, 10: 0xD00}
E = {1: 0x81, 2: 0x400, 3: 0x1A00, 4: 0x3FD, 5: 0x1800, 6: 0x12A6, 10: 0x285A, 11: 0x30, 12: 0x3A0, 14: 0xFFFF}
R = {3: 0x100, 4: 0x880, 5: 1, 7: 0x3A0, 8: 0x400, 9: 0x30, 11: 1, 12: 1, 13: 0x110}
A = {1: 0x1485, 3: 0x31, 4: 0x482, 5: 0xCFF, 6: 0xA7F, 7: 0xF01, 8: 0x1101, 9: 1, 10: 0x440, 11: 2, 12: 0x882,
     15: 7, 16: 2, 17: 0x11C3, 18: 0x11C4}
P_CLEAR = (6, 9, 14)
W06A0001600B40034 = [0x06A00016, 0x00B40034, 0x8BFFF105]
W02E0001602145560 = [0x02E00016, 0x02145560, 0xEE2DAC65]
W06A000160004000401 = [0x06A00016, 0x00040004, 0x8A000105]
ROWS = [("none", []), ("06a0001600b40034", W06A0001600B40034), ("02e0001602145560", W02E0001602145560), ("06a000160004000401", W06A000160004000401), ("all", W06A0001600B40034 + W02E0001602145560 + W06A000160004000401)]


def frame():
    w = []
    for i in range(5):
        w += K.asm("ldi s9, #%#x" % (0x70 + i)) + K.store(9, 0x2EC0 + i) + [K.NOP]
    lines = ["rimm R%d, #%#x" % (k, 0) for k in range(1, 16)]
    lines += ["rimm R%d, #%#x" % kv for kv in R.items()]
    lines += ["lda A%d, #%#x" % (k, A.get(k, 0)) for k in range(1, 19) if k != 13]
    lines += ["lde e%d, #%#x" % (k, E.get(k, 0)) for k in range(1, 16)]
    for k in range(1, 16):
        if k != 13:
            lines += K.load24(k, S.get(k, 0))
    lines += ["ldi s13, #0"] + K.p_all(1) + ["x18.pclr p%d" % k for k in P_CLEAR]
    return w + K.asm(*lines) + [K.NOP]


def readout():
    w = []
    for i in range(2):
        w += K.asm("lde e2, #%#x" % (0x2EC2 + i)) + [0x64102049] + K.asm("lde e1, #%#x" % (0x700 + i))
        w += [0x2007C00F, 0x21238000]  # Y:[e1] <- s9
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, word) in enumerate(ROWS, 1):
            K.write(out, name, frame() + word + [K.NOP] * 3 + readout() + K.asm("x17.halt") * 0x40)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out534"))
