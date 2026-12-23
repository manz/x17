"""Four-hundred-and-eighty-seventh round: what else counts in a run of words loop.

ck89 puts e3 at 49410005 entering the loop (0x1A00 at exit, 2 a pass over 0xFF passes), so e1 is
43010445 there (0x1495: e3 <- e1 + 1), and kit 485 has 40000003 00000000 .. leave on (new e1 > 0); yet silicon
leaves after 0xFF passes.  Kit 463's A frame, p all 0, then kit 476's s9 <- e1 copy:
  w_QQQQ:    00000003 3fe8a119 .. / c0800019 09c28001 .. / 00000002 2000a118 .. alone (their e1 writes).
  loop_<v>:  e1 <- v, the image's 40000003 00000000 ....00000002 2000a118 .. (4 words, 00000003 3fe8a119 .. jr -6), no END.
  end_<v>:   e1 <- v, the image's 8021a016 02185000 ....00000002 2000a118 .. (8021a016 02185000 ..'s long END, then 0x1495, the loop).
Passes = (A1 - start) / 2 (40000003 00000000 ..'s A1 += 2; 8021a016 02185000 .. sets A1 0xD00).  Read 292 bytes.  Wipe first.

    python3 -I mk487.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk475  # noqa: E402
import mk476  # noqa: E402

WORD = {q: w for q, w in mk475.WORDS}
LOOP = [0x40000003000000000140E0008080040100046820, 0x000000033FE8A119, 0xC080001909C28001, 0x000000022000A118]


def span(qs):
    return [x for q in qs for x in WORD[q]]


def lde(v):
    return K.asm("lde e1, #%#x" % v) + [K.NOP]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("w_%04x" % q, WORD[q]) for q in (0x000000033FE8A119, 0xC080001909C28001, 0x000000022000A118)]
    rows += [("loop_%04x" % v, lde(v) + span(LOOP)) for v in (4, 0x10, 0x200, 0x1801)]
    rows += [("end_%04x" % v, lde(v) + span([0x8021A01602185000, 0x000000030000A118] + LOOP)) for v in (3, 0x0F, 0x1800)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w + [K.NOP] + mk476.E1S9, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out487"))
