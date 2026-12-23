"""Hundred-and-seventieth round: 81d4a16b / 80580dac with the program's pass-2 inputs (04d48017 120b00c0 .. split).

In packet 0 x17's 0x6E8..04043808 loop enters 100b89cb twice.  Pass 2: 81d4a16b reads Y:[e11 =
0x288E] = 0x1F into R7 / A9, then 80580dac (pcond p2, R12, A0, cond 27: R12 == 0) sets p2 with
R12 = 0, so 484004cb's jmp (mode 2, on p2 clear) falls through to 42641327 and the 04d48017 120b00c0 .. trap.  Silicon
never reaches 42641327: its pass-2 p2 is 0.
Each file: seeds; p as x17 has it at both arrivals (PROG_P, p2 clear); e11 = 0x288E,
Y:[0x288E] = 0x1F (st.wr of s11), R12 = R; the two words; three nops; slots 0..3 = p2, R7, R12, A9.
Read 16 bytes.
  r12_0     R12 0 (x17's pass 2)
  r12_1     R12 1 (x17's pass 1)
  r12_m     R12 0xFFFF

    python3 -I mk170.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORDS = [0x81D4A16B, 0x80580DAC]
PROG_P = (1, 3, 4, 6, 8, 9, 10, 12, 13, 14)  # x17's p at both 81d4a16b arrivals (p2 clear)
CASES = (("r12_0", 0), ("r12_1", 1), ("r12_m", 0xFFFF))


def kit(r12):
    pre = K.p_all(0) + ["x18.pset p%d" % k for k in PROG_P] + ["ldi s11, #0x1f"]
    w = K.seeds() + K.asm(*pre) + [K.NOP] + K.store(11, 0x288E) + [K.NOP]
    w += K.asm("lde e11, #0x288e", "rimm R12, #%#x" % r12) + [K.NOP, K.NOP] + WORDS + [K.NOP, K.NOP, K.NOP]
    w += K.out_r(7, 1) + K.out_r(12, 2) + K.out_a(9, 3)
    return w + K.out_p(2, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, r12) in enumerate(CASES, 1):
            K.write(out, name, kit(r12))
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out170"))
