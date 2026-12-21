"""Four-hundred-and-fourth round: kit 365's run-2 stretch again, from p all 1.

Kit 365 swept every AAC route word 0xE09 .. 0xEEF alone from p all 0, so p clears and p-gated
writes never showed; ck34 has p6 / p7 cleared on silicon in this stretch (p7 before 0xEA3, p6 in
0xEC3 .. 0xED3).  Same words, same census.py _a frame, p all 1, gen.py (A) and shifted (B) seeds.
  QQQQ_S    word at AAC q 0xQQQQ, seeds S.
Read 292 bytes.  Wipe first.

    python3 -I mk404.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk365  # noqa: E402

LO, HI = 0xE09, 0xEEF


def kit(words, shift):
    w = C.seeds(shift) + K.asm(*K.p_all(1)) + [K.NOP] + list(words) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [(q, w) for q, w in mk365.WORDS if LO <= q <= HI or 0x1617 <= q <= 0x166B]
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, words in rows:
            for s in "AB":
                i += 1
                name = "%04x_%s" % (q, s)
                K.write(out, name, kit(words, s == "B"))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out404"))
