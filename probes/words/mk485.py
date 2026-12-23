"""Four-hundred-and-eighty-fifth round: what ends a run of words loop.

ck89: silicon leaves the loop after about 0x100 passes (A1 0xCFE -> 0xEFE, A7 0xD03 -> 0xF01,
A4 0x680 -> 0x87E, 2 a pass) where 1626's p7 <- (new e1 > 0) from e1 = 0x1600 gives 0x1600;
e3 ends at 0x1A00 (x17 0x4201) and s2 at 0x7FFF00.  Kit 463's A frame, p all 0:
  b_<v>:  e1 <- v, then 40000003 00000000 .. alone (e1 -= 1, p7 from the count), then
          kit 476's s9 <- e1 copy (the s9 cell is e1 after the word).  v = 1, 0, 0x8001, 0x8000,
          0x100, 0x101, 0x1600, 0x1601, 0x1501, 0x1500, 0x200.
  a1_<v>: e3 <- v, then 00000003 3fe8a119 .. alone with p7 clear (its e3 step and any counter): v = 0x1601, 0xFFFF.
  ab_<v>: likewise 00000002 2000a118 ...
Read 292 bytes.  Wipe first.

    python3 -I mk485.py [OUTDIR]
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
import mk475  # noqa: E402
import mk476  # noqa: E402

WORD = {q: w for q, w in mk475.WORDS}


def kit(q, reg, v):
    w = mk463.xplants(False) + mk461.plant(False) + C.seeds(False) + K.asm(*K.p_all(0))
    w += K.asm("lde %s, #%#x" % (reg, v)) + [K.NOP] + WORD[q] + [K.NOP]
    w += (mk476.E1S9 if reg == "e1" else []) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("b_%04x" % v, kit(0x40000003000000000140E0008080040100046820, "e1", v)) for v in (1, 0, 0x8001, 0x8000, 0x100, 0x101, 0x1600, 0x1601, 0x1501, 0x1500, 0x200)]
    rows += [("a1_%04x" % v, kit(0x000000033FE8A119, "e3", v)) for v in (0x1601, 0xFFFF)]
    rows += [("ab_%04x" % v, kit(0x000000022000A118, "e3", v)) for v in (0x1601, 0xFFFF)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out485"))
