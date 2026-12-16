"""P6: x02's A-step functions 16..31 -- bit-reversed or other modulo addressing?

x02.aa: A3 <- f(A3, R5) with fn = w2[26:22] and an optional wrap register R<k> (k = w3[18:15]).
fn 0..15 are measured (x+1, x-1, x+r, x-r, -x, x; 6..11 the same with agu_xr's wrap-once
modulo, 963); fn 16..31 never were.  The OptimoDE audio engine claims single-cycle bit-reverse
and modulo addressing on every mode; none is known on sm1.

Each file: one fn, eight x02.aa steps, A3 stored after each (slot i, i = 0..7; kitlib: Y:0x700 + 2i, 0x701 + 2i).
Runs:  r1  A3 = 0,    R5 = 0x100, k = 0        reverse-carry add over 9 bits: 0 100 80 180 40 140 c0 1c0
       r2  A3 = 0,    R5 = 8,     k = 0        reverse-carry over 4 bits: 0 8 4 c 2 a 6 e
       r3  A3 = 0x10, R5 = 3,     k = 7, R7 = 0x14   (a modulo or clamp other than wrap-once)
       r4  A3 = 1,    R5 = 1,     k = 0        plain sequence to name the op
Controls: fn 2 (x + r) and fn 8 (x + r, wrap-once) on the same runs.

    python3 -I mk.py OUTDIR
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

RUNS = {"r1": (0, 0x100, 0), "r2": (0, 8, 0), "r3": (0x10, 3, 7), "r4": (1, 1, 0)}


def words(fn, a0, r, k):
    w = K.seeds() + K.asm("lda A3, #%#x" % a0, "rimm R5, #%#x" % r, "rimm R7, #0x14") + [K.NOP]
    step = K.asm("x02.aa A3, A3, R5, #%d, A0, A0" % fn)
    step[3] = (step[3] & ~(0xF << 15)) | k << 15      # the assembler takes #k on fn 6..11 only
    for i in range(8):
        w += step + [K.NOP, K.NOP] + K.out_a(3, i)
    return w


def rev(v, n):
    return int(format(v & ((1 << n) - 1), "0%db" % n)[::-1], 2)


def seq(f, a0, r):
    out, a = [], a0
    for _ in range(8):
        a = f(a, r)
        out.append(a & 0xFFFF)
    return " ".join("%x" % x for x in out)


def main(out):
    os.makedirs(out, exist_ok=True)
    lines = ["# P6 agu-fn: slot i = A3 after step i (i = 0..7); read 32 bytes",
             "# hypotheses per run (A3 after each step):"]
    for name, (a0, r, k) in RUNS.items():
        lines.append("#  %s x+r:       %s" % (name, seq(lambda a, r: a + r, a0, r)))
        lines.append("#  %s x-r:       %s" % (name, seq(lambda a, r: a - r, a0, r)))
        for n in (16, 9, 4):
            lines.append("#  %s revcarry%-2d: %s" % (name, n, seq(lambda a, r, n=n: rev(rev(a, n) + rev(r, n), n) | (a & ~((1 << n) - 1)), a0, r)))
    lines.append("#  r3 wrap-once (fn 8): sum >= 0x14 -> sum - 0x14: %s" % seq(lambda a, r: a + r - 0x14 if a + r >= 0x14 else a + r, 0x10, 3))
    lines.append("# controls: fn 2 = x+r rows, fn 8 = x+r with r3 wrapping; anything else on fn 16..31 is new")
    for fn in [2, 8] + list(range(16, 32)):
        for name, (a0, r, k) in RUNS.items():
            K.write(out, "fn%02d_%s" % (fn, name), words(fn, a0, r, k))
    with open(os.path.join(out, "EXPECT"), "w") as f:
        f.write("\n".join(lines) + "\n")


main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
