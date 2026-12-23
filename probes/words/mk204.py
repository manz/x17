"""Two-hundred-and-fourth round: the 406cc0a7 loop's way back, f2200c8b .. 4f0281d5 a1600301.

fp17 / fp18: pass 1 enters with e8 0x64, p2 1 (as x17); pass 2 has e8 0x20, p2 0, s1 0, p5 0.
The way back is 0xAA9 -> 0x1760 ldi s1, 549a096d ptst p5, 14012808 br -> 0x1787 (x00, ctl 1, slots
0d118063 00000000 .. / 4f0281d5 a1600301) -> 0xAB9 -> 0xB08 -> 0xAA3.  Which word writes e8 / p2 / s1 / p5?
00000380 ccc80000 ..'s jump (q - 0xCCE) would leave the frame: m1787 is the word with f15 = 3 (w1 0x000C0000,
w2 bit 0 clear), so it lands in the twelve nops.  prog is x17's p at 00000380 ccc80000 ..: p0..p6, p8, p10,
p12..p14.  Every file: the 69-slot readout (kit 177's), 276 bytes.
  m1787_prog / m1787_p0   00000380 ccc80000 .. with f15 = 3, p prog / all 0
  w178e_prog / w178e_p0   0d118063 00000000 01400000 00001405 2e4a0000 00000100
  w1794_prog              4f0281d5 a1600301 4f0281d5 a1600301, p prog
  w1760_prog              f2200c8b (ldi s1, #0x64), p prog

    python3 -I mk204.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk184 import full  # noqa: E402

M00000380CCC80000 = [0x00000380, 0x000C0000, 0x000000CE, 0x00500001, 0x00200000, 0x1C000000, 0x00000000]
W0D1180630000000001400000000014052E4A0000 = [0x0D118063, 0x00000000, 0x01400000, 0x00001405, 0x2E4A0000, 0x00000100]
W4F0281D5A1600301 = [0x4F0281D5, 0xA1600301]
WF2200C8B = [0xF2200C8B]
PROG_P = (1, 2, 3, 4, 5, 6, 8, 10, 12, 13, 14)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("m1787_prog", full(M00000380CCC80000, 0, PROG_P)),
        ("m1787_p0", full(M00000380CCC80000, 0, ())),
        ("w0d1180630000000001400000000014052e4a0000_prog", full(W0D1180630000000001400000000014052E4A0000, 0, PROG_P)),
        ("w0d1180630000000001400000000014052e4a0000_p0", full(W0D1180630000000001400000000014052E4A0000, 0, ())),
        ("w4f0281d5a1600301_prog", full(W4F0281D5A1600301, 0, PROG_P)),
        ("wf2200c8b_prog", full(WF2200C8B, 0, PROG_P)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out204"))
