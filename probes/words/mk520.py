"""Five-hundred-and-twentieth round: 41bf928a and 00a55800 00500000 ..'s X stores.

Kit 519: 40021190 602c868b .. 00000016 90040000 ..'s copy is right alone, Y:0x108B <- X:0x14A2; ck122 has X:0x14A2 = X:0x14A4
= 0 at 00c00056 08046002 .., but silicon ends packet 0 with Y:0x108B = Y:0x1090 = 1, so something on 1656's path
writes 1 there first.  x17's only X stores on it are 41bf928a (41bf928a: X:0x11C4 <- Y:0x2ECE) and
00a55800 00500000 .. (X:0x11C3 <- 0xFFFFFF).  Kit 463's frames; X:0x11C3, 0x11C4, 0x14A2, 0x14A4 <- 0x31 .. 0x34,
Y:0x2ECE <- 5 (kit 477's store), the route's e1 0x14F7, e4 0x2ECE, A13 0x14AF, the word, then
s9 .. s12 <- those X cells (dld through A13):
  <q>_<f>_<p>.
Read 292 bytes.  Wipe first.

    python3 -I mk520.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk459  # noqa: E402
import mk463  # noqa: E402
import mk477  # noqa: E402

WORDS = [
    (0x41BF928A, [0x41BF928A]),
    (0x00A5580000500000, [0x00A55800, 0x00500000, 0x00443800, 0x00D0000F, 0xD021A020, 0x06000036, 0x00000000]),
]
XCELLS = [(9, 0x11C3), (10, 0x11C4), (11, 0x14A2), (12, 0x14A4)]


def body(word):
    pre = mk459.plant([(a, 0x31 + i) for i, (_, a) in enumerate(XCELLS)])
    pre += K.asm(*K.load24(14, 5)) + K.asm("lde e1, #0x2ece") + mk477.STORE
    pre += K.asm("lde e1, #0x14f7", "lde e4, #0x2ece", "lda A13, #0x14af")
    post = []
    for k, a in XCELLS:
        post += K.asm("lda A13, #%#x" % a) + [K.NOP] + K.asm("dld s%d, A13, s0, e0" % k) + [K.NOP]
    return pre + [K.NOP] + word + [K.NOP, K.NOP] + post


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, f, p), w, f == "B", p) for q, w in WORDS for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(body(w), b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out520"))
