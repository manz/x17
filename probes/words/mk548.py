"""Five-hundred-and-forty-eighth round: the output copy loop, a run of words, at its own q.

Silicon ends packet 0 with A4 = 0x87F and A12 = 0xC7F, 1022 steps past x17's values at 02c00058 00046562 ..: the
words from there to 0x137F are a loop, 06a00016 00b40034 .. its jump on p6 and e4 its count.  x17 runs it once
(1665).  X:0x400 + i <- 4 (0x100 + i), X:0x500 + i <- 4 (0x200 + i); s5 = s6 = 2, s7 = 0x80, e8 0,
A4 0x401, A12 0x500, e1 = Y:0x700, e4 = N; the words; then
  cells 0 ..: what the loop stored (a sample stores as its 0x100 + i / 0x200 + i);
  cells 0x80 .. 0x87: e1, e4, A4, A12 as halfword pairs (kitlib's).
  n<N>: N = 1, 2, 3, 4, 8, 0x20.
Read 292 bytes.  Wipe first.

    python3 -I mk548.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk459  # noqa: E402
import mk476  # noqa: E402
import mk538  # noqa: E402

START = 0x135D
CELLS = [(0x400 + i, 4 * (0x100 + i)) for i in range(0x28)] + [(0x500 + i, 4 * (0x200 + i)) for i in range(0x28)]
WORDS = [
    (0x135D, [0x00000062, 0x00000040, 0x00180000, 0x0200000C, 0x1C08283A, 0x80024AA0]),
    (0x1363, [0x00000036, 0x16664000, 0x6A00202C]),
    (0x1366, [0x06C00056, 0x00856000, 0xEC350085]),
    (0x1369, [0x02E00016, 0x02185560, 0xEE28AC60]),
    (0x136C, [0x06A00016, 0x00040004, 0x8A000105]),
    (0x136F, [0x02C00058, 0x00046562, 0x00670005, 0xE2023000]),
    (0x1373, [0x00E00018, 0x08428066, 0x0002A451, 0x02060000]),
    (0x1377, [0x06A00016, 0x00B40034, 0x8BFFF105]),
    (0x137A, [0x02E00016, 0x02145560, 0xEE2DAC65]),
    (0x137D, [0x06A00016, 0x00040004, 0x8A000105]),
    (0x1380, [0xDC333031, 0x20240305]),
    (0x1382, [0x06E00016, 0x00040002, 0x8C000105]),
    (0x1385, [0x58200087]),
    (0x1386, [0x00040230, 0x40177000]),
    (0x1388, [0x41800628]),
]


def kit(n):
    w = mk459.plant(CELLS) + K.asm(*K.p_all(0))
    w += K.asm("ldi s5, #2", "ldi s6, #2", "ldi s7, #0x80", "lde e8, #0", "lda A4, #0x401",
               "lda A12, #0x500", "lde e1, #0x700", "lde e4, #%d" % n) + [K.NOP]
    w += K.asm("jmp #0x1, #0x0, #%#x" % (START - len(w))) + [K.NOP] * 2
    w = mk538.pad(w, START)
    for q, ws in WORDS:
        assert len(w) == q
        w += ws
    w += [K.NOP] * 4 + mk476.E1S9
    w += K.out_s(9, 0x80 // 2) + K.out_e(4, 0x82 // 2) + K.out_a(4, 0x84 // 2) + K.out_a(12, 0x86 // 2)
    return w + mk538.HALT * 0x40


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, n in enumerate((1, 2, 3, 4, 8, 0x20), 1):
            K.write(out, "n%d" % n, kit(n))
            f.write("%d n%d one 292\n" % (i, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out548"))
