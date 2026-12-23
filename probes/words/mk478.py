"""Four-hundred-and-seventy-eighth round: which p 40000003 1fc80001 .. and 00000003 3fe8a119 .. jump on.

Kit 475: both jump with p all 1 and fall through with p all 0 (40000003 1fc80001 .. s2 <- X:[A5], A5 -= 2;
00000003 3fe8a119 .. s1 <- 0, s2 <- y8(e3), e3 += 1, A4 += 1).  40000003 1fc80001 ..'s w1 is 154118d9 1fc80003 ..'s 1fc8 (-14, p1 in 466);
00000003 3fe8a119 ..'s w1[28:18] reads -6.  On the route 40000003 1fc80001 .. runs in b0a80001 0000a500 ..'s END shadow with p mostly 1.
Kit 466's frame per word: only p_K set (QQQQ_pK), K = 1..15, and p all 0 (QQQQ_none).  A jump
shows as unwritten cells.  Read 292 bytes.  Wipe first.

    python3 -I mk478.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import census as C  # noqa: E402
import mk461  # noqa: E402
import mk463  # noqa: E402

WORDS = [
    (0x400000031FC80001, [0x40000003, 0x1FC80001, 0xB54A0000, 0x00000005, 0x00042810, 0x0005C102]),
    (0x000000033FE8A119, [0x00000003, 0x3FE8A119, 0xB0080284, 0x18000004, 0x00001810, 0x003DC000]),
]


def kit(word, k):
    w = mk463.xplants(False) + mk461.plant(False) + C.seeds(False) + K.asm(*K.p_all(0))
    if k:
        w += K.asm("x18.pset p%d" % k)
    w += [K.NOP] + word + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for q, word in WORDS:
        rows += [("%04x_none" % q, kit(word, 0))] + [("%04x_p%d" % (q, k), kit(word, k)) for k in range(1, 16)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out478"))
