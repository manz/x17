"""Two-hundred-and-seventh round: 549a096d's ptst p5 (549a096d) in the program's register state.

fp22: f2200c8b / 549a096d / 14012808 run once a pass, yet the br at 14012808 falls through on silicon;
kits 194 / 205 / 206 (kit seeds, s_k = 0x100k + 0x23) set p5 and take it.  x17 reads the ptst
as row 001 (b = s0), rel h[18:15] = 4, a = s1.  The program at 406cc0a7 has s1 0, s4 4, s7 0x1F,
s8 1, every other s 0 (f2200c8b then loads s1 0x64).  Is b really s4 (s1 0x64 vs 4)?  Each file:
seeds, the overrides, p prog (p0..p4, p6, p8, p10, p12..p14), ptst; br p5 +0x25; the
fall-through sets s12 2 and the br target s12 3; then kit 177's readout (s12 slot 11, p5 slot
58).  Read 276 bytes.
  s4_4       s1 0x64, s4 4
  s4_seed    s1 0x64 (s4 the seed 0x423): kit 205's case
  s4_64      s1 0x64, s4 0x64
  s1_3       s1 3, s4 4
  prog_s     every s as the program's (s1 0x64, s4 4, s7 0x1F, s8 1, the rest 0)
  s8_1       s1 0x64, s8 1 (s4 the seed)

    python3 -I mk207.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk175 import jmp17  # noqa: E402
from mk177 import readout  # noqa: E402

PTST, BR = 0x549A096D, 0x14012808
PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)
OUT = 0x100
PROG_S = {1: 0x64, 4: 4, 7: 0x1F, 8: 1}


def frame(svals):
    lines = ["ldi s%d, #%#x" % (k, v) for k, v in svals.items()]
    w = K.seeds() + K.asm(*lines, "ldi s12, #0", *mk180.p_lines(0, PROG_P)) + [K.NOP, K.NOP]
    w += [PTST, BR]
    br = len(w) - 1
    w += [K.NOP, K.NOP] + K.asm("ldi s12, #2")
    w += jmp17(OUT - len(w))
    w += [K.NOP] * (br + 0x25 - len(w)) + K.asm("ldi s12, #3")
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    every = {k: PROG_S.get(k, 0) for k in (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 14, 15)}
    files = (
        ("s4_4", frame({1: 0x64, 4: 4})),
        ("s4_seed", frame({1: 0x64})),
        ("s4_64", frame({1: 0x64, 4: 0x64})),
        ("s1_3", frame({1: 3, 4: 4})),
        ("prog_s", frame(every)),
        ("s8_1", frame({1: 0x64, 8: 1})),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out207"))
