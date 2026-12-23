"""Four-hundred-and-thirty-eighth round: the load addresses of a run of words.

Kit 437 (seeds A / B): 60a739d7 0d000500 .. writes e4 (0x44F3 / 0x26B3), 609e4004 0044053a .. e4 (0x43D4 / 0x2594) and A12
(0x1011 / 0x145D), 4300028a R12 and 40003089 e8 (0x1011 / 0x145D too): no sum of seeds fits, so
loads of unwritten cells.  Here every cell a seed register could address holds a value naming
it: Y:[a] = a ^ 0x5000 (Y rows) or X:[a] = a ^ 0x6000 (X rows), a over seed A's e (0x1010 ..
0x10F0), A (0x210 .. 0x2F0) and R (0x3001 .. 0x300F) values and their neighbours +-1.  Each
word alone, census.py's _a frame, gen.py seeds A, p all 1:
  QQQQ_y / QQQQ_x
Read 292 bytes.  Wipe first.

    python3 -I mk438.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = [
    (0x4300028A01, [0x4300028A]),
    (0x60A739D70D000500, [0x60A739D7, 0x0D000500, 0x000E0010]),
    (0x609E40040044053A, [0x609E4004, 0x0044053A, 0x60180000, 0x20000000, 0x00000000, 0x03040000]),
    (0x40003089, [0x40003089]),
]


def cells():
    out = set()
    for k in range(1, 16):
        for base in (0x1000 + 0x10 * k, 0x200 + 0x10 * k, 0x3000 + k):
            out.update((base - 1, base, base + 1))
    return sorted(out)


def fill(bank):
    w = []
    for a in cells():
        if bank == "y":
            w += K.asm("ldi s2, #%#x" % (a ^ 0x5000)) + [K.NOP] + K.store(2, a) + [K.NOP]
        else:
            w += K.asm("lda A1, #%#x" % a, "ldi s2, #%#x" % (a ^ 0x6000)) + [K.NOP] + K.asm("stx A1, s2") + [K.NOP]
    return w


def kit(word, bank):
    body, _ = C.dump_a()
    return fill(bank) + C.seeds(False) + K.asm(*K.p_all(1)) + [K.NOP] + word + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s" % (q, b), kit(w, b)) for q, w in WORDS for b in "yx"]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out438"))
